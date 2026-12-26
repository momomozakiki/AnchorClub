import 'package:anchorclub_mobile/main.dart';
import 'package:anchorclub_mobile/src/bottom_bar.dart';
import 'package:anchorclub_mobile/src/code_view.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/screens/confirm_screen.dart';
import 'package:anchorclub_mobile/src/screens/home_screen.dart';
import 'package:anchorclub_mobile/src/screens/pin_screen.dart';
import 'package:anchorclub_mobile/src/screens/receive_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'fake_companies_api.dart';
import 'fake_introductions_api.dart';
import 'fake_rewards_api.dart';
import 'harness.dart';

const code = 'ACPT1.abcdefghijklmnopqrstuvwxyz012345';

void main() {
  final camera = find.byType(FakeCamera, skipOffstage: false);

  group('bottom bar', () {
    testWidgets('has five places in order and stays on all of them', (tester) async {
      await start(tester, FakePointsApi());
      expect([for (final i in BarItem.values) i.label], ['Top up', 'Scan', 'Home', 'Offers', 'Me']);
      var x = 0.0;
      for (final item in BarItem.values) {
        final at = tester.getCenter(find.byKey(Key('bar-${item.name}'))).dx;
        expect(at, greaterThan(x));
        x = at;
      }
      for (final item in BarItem.values) {
        await tapKey(tester, 'bar-${item.name}');
        expect(tester.widget<BottomBar>(find.byType(BottomBar)).current, item);
        expect(find.byType(BackButton), findsNothing);
      }
    });

    testWidgets('a tap on the raised top of Home works', (tester) async {
      await start(tester, FakePointsApi());
      await tapKey(tester, 'bar-me');
      expect(find.byType(HomeScreen), findsNothing);
      await tester.tapAt(tester.getRect(find.byType(BottomBar)).topCenter + const Offset(0, 6));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('Android back goes to Home first, then leaves the app', (tester) async {
      var left = false;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.pop') left = true;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await start(tester, FakePointsApi());
      for (final tab in ['topUp', 'scan', 'offers', 'me']) {
        await tapKey(tester, 'bar-$tab');
        await back(tester);
        expect(find.byType(HomeScreen), findsOneWidget, reason: tab);
        expect(left, isFalse);
      }
      await back(tester);
      expect(left, isTrue);
    });

    testWidgets('is not on the PIN, Receive, code and Confirm screens', (tester) async {
      final api = FakePointsApi()..scanned = {'ok': true, 'action': 'collect', 'amount': 50, 'other': 'Bob'};
      late void Function(String) feed;
      await start(tester, api, scanner: (onCode) {
        feed = onCode;
        return const FakeCamera();
      });
      for (final (tab, key, screen) in [
        ('me', 'pin', PinScreen),
        ('home', 'receive', ReceiveScreen),
        ('topUp', 'make', CodeView),
      ]) {
        await tapKey(tester, 'bar-$tab');
        await tapKey(tester, key);
        expect(find.byType(screen), findsOneWidget);
        expect(find.byType(BottomBar), findsNothing);
        await back(tester);
      }
      await tapKey(tester, 'bar-scan');
      feed(code);
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsOneWidget);
      expect(find.byType(BottomBar), findsNothing);
    });
  });

  group('camera', () {
    testWidgets('is on only while Scan is chosen', (tester) async {
      await start(tester, FakePointsApi());
      expect(camera, findsNothing);
      for (final other in ['topUp', 'home', 'offers', 'me']) {
        await tapKey(tester, 'bar-scan');
        expect(camera, findsOneWidget);
        await tapKey(tester, 'bar-$other');
        expect(camera, findsNothing, reason: other);
      }
    });

    testWidgets('the real one goes off in the background, comes back, and stops with the tab', (tester) async {
      const channel = MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');
      final messenger = tester.binding.defaultBinaryMessenger;
      final asked = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'start' || call.method == 'stop') asked.add(call.method);
        return switch (call.method) {
          'state' => 1, // allowed
          'start' => {
              'textureId': 1,
              'cameraDirection': 1,
              'currentTorchState': 0,
              'numberOfCameras': 1,
              'handlesCropAndRotation': true,
              'naturalDeviceOrientation': 'PORTRAIT_UP',
              'sensorOrientation': 90,
              'size': {'width': 100.0, 'height': 100.0},
            },
          _ => null,
        };
      });
      for (final name in ['event', 'deviceOrientation']) {
        messenger.setMockStreamHandler(EventChannel('dev.steenbakker.mobile_scanner/scanner/$name'),
            MockStreamHandler.inline(onListen: (_, _) {}));
      }
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(AnchorClubApp(
          api: FakePointsApi(), club: FakeClubApi(), companies: FakeCompaniesApi(), rewards: FakeRewardsApi(), introductions: FakeIntroductionsApi(), auth: FakeAuth(signedIn: true)));
      await tester.pumpAndSettle();
      expect(asked, isEmpty);
      await tester.tap(find.byKey(const Key('bar-scan')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      // The scanner may ask for a stop of an older camera before each start, so only the last word counts.
      expect(asked.last, 'start');

      void go(List<AppLifecycleState> states) => states.forEach(tester.binding.handleAppLifecycleStateChanged);
      go([AppLifecycleState.inactive]);
      await tester.idle();
      expect(asked.last, 'start', reason: 'the question for camera permission only makes the app inactive');
      // No pump here: a hidden app draws no frames.
      go([AppLifecycleState.hidden, AppLifecycleState.paused]);
      await tester.idle();
      expect(asked.last, 'stop');
      go([AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await tester.pump();
      await tester.pump();
      expect(asked.last, 'start');

      await tester.tap(find.byKey(const Key('bar-home')), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(asked.last, 'stop');
    });

    testWidgets('one scan opens Confirm once, camera off; after paying, Home has the new balance', (tester) async {
      final api = FakePointsApi()
        ..scanned = {'ok': true, 'action': 'pay', 'amount': 400, 'other': 'Bob (Earth Card ID No. 00000002)', 'needs_pin': true};
      late void Function(String) feed;
      await start(tester, api, scanner: (onCode) {
        feed = onCode;
        return const FakeCamera();
      });
      await tapKey(tester, 'bar-scan');
      feed(code);
      feed(code);
      await tester.pumpAndSettle();
      feed(code);
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmScreen, skipOffstage: false), findsOneWidget);
      expect(api.calls.where((c) => c == 'preview').length, 1);
      expect(camera, findsNothing);

      await tester.enterText(find.byKey(const Key('pin')), '135790');
      await tapKey(tester, 'confirm');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('600 points'), findsOneWidget);
    });

    testWidgets('stays off while Confirm covers the shell, and after coming back', (tester) async {
      final api = FakePointsApi()..scanned = {'ok': true, 'action': 'collect', 'amount': 50, 'other': 'Bob'};
      late void Function(String) feed;
      await start(tester, api, scanner: (onCode) {
        feed = onCode;
        return const FakeCamera();
      });
      await tapKey(tester, 'bar-scan');
      feed(code);
      await tester.pump();
      expect(camera, findsNothing, reason: 'off at once, not only when Confirm has opened');
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsOneWidget);
      expect(camera, findsNothing);
      await back(tester);
      expect(camera, findsNothing);
      await tapKey(tester, 'bar-scan');
      expect(camera, findsOneWidget);
    });
  });

  group('home', () {
    testWidgets('asks for no news or offers, and works without the profile', (tester) async {
      final club = FakeClubApi()..failure = 'Down';
      await start(tester, FakePointsApi(), club: club);
      expect(club.calls.toSet(), {'myProfile'});
      expect(find.text('1,000 points'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Element')), findsNothing);
      await tapKey(tester, 'receive');
      expect(find.byType(ReceiveScreen), findsOneWidget);
    });

    testWidgets('shows at most five rows, and See all opens History', (tester) async {
      final api = FakePointsApi()
        ..rows = [
          for (var i = 0; i < 8; i++)
            LedgerEntry(createdAt: DateTime(2026, 12, 18, 9, i), amount: i + 1, balanceAfter: 0, kind: 'type_issue'),
        ];
      await start(tester, api);
      expect(find.text('Membership points', skipOffstage: false), findsNWidgets(5));
      await tapKey(tester, 'see-all');
      expect(find.text('18 Dec 2026'), findsOneWidget);
      expect(find.text('Membership points'), findsAtLeastNWidgets(6));
    });

    testWidgets('losing the connection keeps the old figures and says so', (tester) async {
      final api = FakePointsApi();
      await start(tester, api);
      api.offline = true;
      await tester.fling(find.text('AnchorClub'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(find.text('1,000 points'), findsOneWidget);
      expect(find.text('These figures may be old. No connection.'), findsOneWidget);
    });

    testWidgets('no connection at the start: a way to try again and to log out, no camera', (tester) async {
      final api = FakePointsApi()..offline = true;
      await start(tester, api);
      expect(find.text('No connection.'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
      await tapKey(tester, 'bar-scan');
      expect(camera, findsNothing);
      await tapKey(tester, 'bar-home');
      api.offline = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('1,000 points'), findsOneWidget);
    });

    testWidgets('hiding the balance hides it on every screen, for screen readers too', (tester) async {
      final semantics = tester.ensureSemantics();
      final api = FakePointsApi()
        ..balance = 1234
        ..rows = [LedgerEntry(createdAt: DateTime(2026, 12, 18), amount: 34, balanceAfter: 1234, kind: 'type_issue')];
      final shown = RegExp(r'1,?234');
      await start(tester, api);
      expect(find.bySemanticsLabel(shown), findsOneWidget);
      await tapKey(tester, 'eye');
      void nothing(String where) {
        expect(find.textContaining(shown), findsNothing, reason: where);
        expect(find.bySemanticsLabel(shown), findsNothing, reason: where);
      }

      expect(find.bySemanticsLabel(RegExp('Balance hidden')), findsOneWidget);
      expect(find.text('+34'), findsOneWidget);
      nothing('home');
      await tapKey(tester, 'see-all');
      nothing('history');
      await back(tester);
      await tapKey(tester, 'send');
      nothing('send');
      await back(tester);
      await tapKey(tester, 'eye');
      expect(find.text('1,234 points'), findsOneWidget);
      semantics.dispose();
    });
  });
}

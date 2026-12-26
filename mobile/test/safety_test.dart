import 'dart:async';

import 'package:anchorclub_mobile/src/code_view.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/screens/admin_screen.dart';
import 'package:anchorclub_mobile/src/screens/confirm_screen.dart';
import 'package:anchorclub_mobile/src/screens/display_name_screen.dart';
import 'package:anchorclub_mobile/src/screens/home_screen.dart';
import 'package:anchorclub_mobile/src/screens/receive_screen.dart';
import 'package:anchorclub_mobile/src/screens/send_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'harness.dart';

const code = 'ACPT1.abcdefghijklmnopqrstuvwxyz012345';

/// Slow or lost connections must never move points twice, or say something that isn't sure.
void main() {
  final serverError = PointsResult.failure('server', 'Something went wrong. Please try again.');

  /// A screen opened over another one, so there is somewhere to go back to.
  Future<void> openOver(WidgetTester tester, PointsApi api, Widget screen) async {
    await tester.pumpWidget(wrap(
        api,
        Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
                child: const Text('Open')))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  group('admin', () {
    Future<void> openDialog(WidgetTester tester) async {
      await tester.tap(find.text('Alice (00000007)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Top up from my stock, or take back'));
      await tester.pumpAndSettle();
    }

    Future<void> topUp(WidgetTester tester, {String amount = '500', String reason = 'Welcome gift'}) async {
      await openDialog(tester);
      final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
      await tester.enterText(fields.at(0), amount);
      await tester.enterText(fields.at(1), reason);
      await tester.enterText(find.byKey(const Key('adjust-pin')), '135790');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('a retry after a lost reply credits once', (tester) async {
      final api = FakePointsApi()..isAdmin = true..loseNextReply = true;
      await tester.pumpWidget(wrap(api, const AdminScreen()));
      await tester.pumpAndSettle();
      await topUp(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('may have been saved'), findsOneWidget);
      expect(find.text('Saved.'), findsNothing);
      await openDialog(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await topUp(tester);
      await tester.pumpAndSettle();
      expect(api.balance, 1500);
      expect(api.keys.toSet(), hasLength(1));

      await topUp(tester);
      await tester.pumpAndSettle();
      expect(api.balance, 2000, reason: 'after an answer, the same details are a new top-up');
    });

    testWidgets('other details get their own key, and don\'t forget the first one', (tester) async {
      final api = FakePointsApi()..isAdmin = true..loseNextReply = true;
      await tester.pumpWidget(wrap(api, const AdminScreen()));
      await tester.pumpAndSettle();
      await topUp(tester);
      await tester.pumpAndSettle();
      await topUp(tester, amount: '20');
      await tester.pumpAndSettle();
      expect(api.balance, 1520);
      await topUp(tester);
      await tester.pumpAndSettle();
      expect(api.balance, 1520);
      expect(api.keys[2], api.keys[0]);
      expect(api.keys[1], isNot(api.keys[0]));
    });

    testWidgets('an answer the server doesn\'t save keeps the key', (tester) async {
      final api = FakePointsApi()..isAdmin = true..loseNextReply = true;
      await tester.pumpWidget(wrap(api, const AdminScreen()));
      await tester.pumpAndSettle();
      await topUp(tester);
      await tester.pumpAndSettle();
      api.refuseNext = PointsResult.failure('too_fast', 'Too many tries. Please wait a minute.');
      await topUp(tester);
      await tester.pumpAndSettle();
      await topUp(tester);
      await tester.pumpAndSettle();
      expect(api.balance, 1500);
    });

    testWidgets('leaving Admin and coming back still credits once', (tester) async {
      final api = FakePointsApi()..isAdmin = true..loseNextReply = true;
      await start(tester, api);
      await tapKey(tester, 'bar-me');
      await tapKey(tester, 'admin');
      await topUp(tester);
      await tester.pumpAndSettle();
      await back(tester);
      await tapKey(tester, 'admin');
      await topUp(tester);
      await tester.pumpAndSettle();
      expect(api.balance, 1500);
    });

    testWidgets('no second submission while one runs', (tester) async {
      final api = FakePointsApi()..isAdmin = true..gate = Completer();
      await tester.pumpWidget(wrap(api, const AdminScreen()));
      await tester.pumpAndSettle();
      await topUp(tester);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.tap(find.text('Alice (00000007)'), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(BottomSheet), findsNothing);
      api.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Saved.'), findsOneWidget);
      expect(find.text('1,500'), findsOneWidget);
    });

    testWidgets('a failed reload says the figures may be old', (tester) async {
      final api = FakePointsApi()..isAdmin = true;
      await tester.pumpWidget(wrap(api, const AdminScreen()));
      await tester.pumpAndSettle();
      api.adminDown = true;
      await topUp(tester);
      await tester.pumpAndSettle();
      expect(find.text('Saved.'), findsOneWidget, reason: 'the top-up itself worked');
      expect(find.textContaining('These figures may be old'), findsOneWidget);
      expect(find.text('1,000'), findsOneWidget);
      api.adminDown = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.textContaining('These figures may be old'), findsNothing);
      expect(find.text('1,500'), findsOneWidget);
    });
  });

  group('confirm', () {
    FakePointsApi paying() => FakePointsApi()
      ..isAdmin = true
      ..scanned = {
        'ok': true, 'action': 'pay', 'amount': 400, 'other': 'Bob (Earth Card ID No. 00000002)', //
        'needs_pin': true, 'can_top_up': true, 'stock': 1000, 'is_super_admin': false,
      };

    Future<void> pay(WidgetTester tester) async {
      await tester.enterText(find.byKey(const Key('pin')), '135790');
      await tester.tap(find.byKey(const Key('confirm')));
      await tester.pump();
    }

    Future<void> openPay(WidgetTester tester, FakePointsApi api) async {
      await openOver(tester, api, const ConfirmScreen(code: code));
      await tester.tap(find.text('Pay from my points'));
      await tester.pumpAndSettle();
    }

    testWidgets('nothing can be changed or left while a payment runs', (tester) async {
      final api = paying()..gate = Completer();
      await openPay(tester, api);
      await pay(tester);
      expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Cancel')).onPressed, isNull);
      expect(tester.widget<SegmentedButton<bool>>(find.byKey(const Key('topup-or-pay'))).onSelectionChanged, isNull);
      expect(
          tester
              .widget<TextField>(find.descendant(of: find.byKey(const Key('pin')), matching: find.byType(TextField)))
              .enabled,
          isFalse);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ConfirmScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ConfirmScreen), findsOneWidget);
      api.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Paid 400 points to Bob (Earth Card ID No. 00000002).'), findsOneWidget);
      await back(tester);
      expect(find.byType(ConfirmScreen), findsNothing);
    });

    testWidgets('after a lost reply: says so, warns before leaving, and a retry pays once', (tester) async {
      final api = paying()..loseNextReply = true;
      await openPay(tester, api);
      await pay(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('may have gone through'), findsOneWidget);
      expect(find.textContaining('safe'), findsOneWidget);
      expect(tester.widget<SegmentedButton<bool>>(find.byKey(const Key('topup-or-pay'))).onSelectionChanged, isNull,
          reason: 'only the same payment is safe to repeat');
      for (final leave in [
        () => back(tester),
        () async {
          await tester.ensureVisible(find.text('Cancel'));
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        },
      ]) {
        await leave();
        expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('History')), findsOneWidget);
        await tester.tap(find.text('Stay'));
        await tester.pumpAndSettle();
        expect(find.byType(ConfirmScreen), findsOneWidget);
      }
      await pay(tester);
      await tester.pumpAndSettle();
      expect(api.balance, 600);
      expect(api.keys.toSet(), hasLength(1));
      expect(find.text('Paid 400 points to Bob (Earth Card ID No. 00000002).'), findsOneWidget);
    });

    testWidgets('after a lost reply it can still be left', (tester) async {
      await openPay(tester, paying()..loseNextReply = true);
      await pay(tester);
      await tester.pumpAndSettle();
      await back(tester);
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsNothing);
    });

    testWidgets('after a refusal nothing is in doubt', (tester) async {
      await openPay(tester, paying()..pin = '000111');
      await pay(tester);
      await tester.pumpAndSettle();
      expect(find.text('Wrong PIN. 4 tries left.'), findsOneWidget);
      expect(find.textContaining('may have gone through'), findsNothing);
      await back(tester);
      expect(find.byType(ConfirmScreen), findsNothing);
    });
  });

  group('code', () {
    Widget view(FakePointsApi api) => wrap(
        api,
        Scaffold(
          body: SingleChildScrollView(
            child: CodeView(
              codeId: 'c',
              qr: 'ACPT1.x',
              expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
              headline: '',
              explain: '',
            ),
          ),
        ));

    testWidgets('no answer is not "expired", and the real answer follows', (tester) async {
      final api = FakePointsApi()..statusDown = true;
      api.codes['c'] = {'status': 'open'};
      await tester.pumpWidget(view(api));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Couldn\'t check this code. Look at History before making a new one.'), findsOneWidget);
      expect(find.textContaining('Nothing was moved'), findsNothing);
      api.statusDown = false;
      api.codes['c']!['status'] = 'used';
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('Done. The other member has used this code.'), findsOneWidget);
      expect(find.textContaining('Couldn\'t check'), findsNothing);
    });

    testWidgets('a fast phone clock doesn\'t end it; the server does', (tester) async {
      final api = FakePointsApi();
      api.codes['c'] = {'status': 'open'};
      await tester.pumpWidget(view(api));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 60));
      await tester.pump();
      expect(find.byKey(const Key('code-result')), findsNothing);
      api.pastTime.add('c');
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('This code has expired. Nothing was moved by it.'), findsOneWidget);
    });
  });

  group('home', () {
    testWidgets('a server error while Display name is open doesn\'t crash it', (tester) async {
      final api = FakePointsApi();
      await start(tester, api);
      final data = tester.widget<HomeScreen>(find.byType(HomeScreen)).data;
      await tapKey(tester, 'bar-me');
      await tapKey(tester, 'change-name');
      api.myAnswer = serverError;
      await data.refresh();
      await tester.enterText(find.byKey(const Key('display-name')), 'Ace');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(DisplayNameScreen), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('card-name'))).data, 'Ace');
      expect(data.access, isNotNull);

      api.myAnswer = PointsResult.failure('not_signed_in', 'Please log in.');
      await data.refresh();
      await tester.enterText(find.byKey(const Key('display-name')), 'Acer');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(data.access, isNull);
    });

    testWidgets('old activity says it may be old', (tester) async {
      final api = FakePointsApi();
      await start(tester, api);
      api.historyDown = true;
      await tester.fling(find.text('AnchorClub'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Paid Bob (Earth Card ID No. 00000002)', skipOffstage: false), findsOneWidget);
      expect(find.textContaining('This list may be old', skipOffstage: false), findsOneWidget);
    });
  });

  group('leaving while a code is being made', () {
    for (final (name, screen) in [('Receive', const ReceiveScreen()), ('Send', null)]) {
      testWidgets('$name cancels it', (tester) async {
        final api = FakePointsApi()..gate = Completer();
        await openOver(tester, api, screen ?? SendScreen(me: await api.my()));
        await tester.enterText(find.byKey(const Key('amount')), '300');
        if (screen == null) await tester.enterText(find.byKey(const Key('pin')), '135790');
        await tester.tap(find.byKey(const Key('make')));
        await tester.pump();
        await back(tester);
        api.gate!.complete();
        await tester.pumpAndSettle();
        expect(api.calls.last, 'cancel:code-1');
      });
    }
  });

  group('Send: a code nobody saw', () {
    Future<void> drop(WidgetTester tester, PointsResult? cancelAnswer) async {
      final api = FakePointsApi()..dropNextCreate = true..cancelAnswer = cancelAnswer;
      await tester.pumpWidget(wrap(api, SendScreen(me: await api.my())));
      await tester.enterText(find.byKey(const Key('amount')), '300');
      await tester.enterText(find.byKey(const Key('pin')), '135790');
      await tester.tap(find.byKey(const Key('make')));
      await tester.pumpAndSettle();
    }

    testWidgets('cancelled: the points are back', (tester) async {
      await drop(tester, null);
      expect(find.textContaining('The points are back in your balance'), findsOneWidget);
    });
    testWidgets('not cancelled: says when they come back', (tester) async {
      await drop(tester, PointsResult.failure('network', FakePointsApi.lost));
      expect(find.textContaining('are back in your balance'), findsNothing);
      expect(find.textContaining(RegExp(r'come back .*\d\d:\d\d.*History')), findsOneWidget);
    });
  });
}

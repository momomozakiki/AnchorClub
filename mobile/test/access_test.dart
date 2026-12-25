import 'package:anchorclub_mobile/src/bottom_bar.dart';
import 'package:anchorclub_mobile/src/screens/admin_screen.dart';
import 'package:anchorclub_mobile/src/screens/home_screen.dart';
import 'package:anchorclub_mobile/src/screens/pin_screen.dart';
import 'package:anchorclub_mobile/src/screens/receive_screen.dart';
import 'package:anchorclub_mobile/src/screens/scan_screen.dart';
import 'package:anchorclub_mobile/src/screens/send_screen.dart';
import 'package:anchorclub_mobile/src/screens/top_up_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'harness.dart';

/// Who can open what, from every place that leads there.
void main() {
  final camera = find.byType(FakeCamera, skipOffstage: false);
  String whyNot(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('why-not'))).data!;

  group('switched off', () {
    final reasons = <String, void Function(FakePointsApi)>{
      'Your points are on hold. Please contact the club.': (a) => a.frozen = true,
      'Your membership is waiting for approval, so points can\'t be moved yet.': (a) => a.approved = false,
      'Point transfers are switched off by the club for now.': (a) => a.transfersOn = false,
    };
    for (final MapEntry(key: why, value: set) in reasons.entries) {
      testWidgets('member: $why', (tester) async {
        final api = FakePointsApi();
        set(api);
        await start(tester, api);
        expect(whyNot(tester), why);
        for (final tile in ['send', 'receive']) {
          await tapKey(tester, tile);
          expect(find.byType(HomeScreen), findsOneWidget, reason: '$tile must not open');
          expect(find.descendant(of: find.byType(SnackBar), matching: find.text(why)), findsOneWidget);
        }
        await tapKey(tester, 'bar-topUp');
        expect(whyNot(tester), why);
        expect(find.byType(TopUpForm), findsNothing);
        await tapKey(tester, 'bar-scan');
        expect(whyNot(tester), why);
        expect(find.byType(ScanScreen), findsNothing);
        expect(camera, findsNothing);
      });

      testWidgets('admin: $why', (tester) async {
        final api = FakePointsApi()..isAdmin = true;
        set(api);
        await start(tester, api);
        await tapKey(tester, 'bar-topUp');
        expect(whyNot(tester), why);
        expect(find.text('Not available right now'), findsNWidgets(3));
        for (final row in ['topup-scan', 'ask-stock', 'topup-own']) {
          await tapKey(tester, row);
          expect(find.byKey(Key(row)), findsOneWidget, reason: '$row must not open');
        }
        await tapKey(tester, 'topup-choose');
        expect(find.byType(AdminScreen), findsOneWidget, reason: 'it doesn\'t use their own points');
      });
    }

    testWidgets('no PIN: Send and topping up a member lead to Set PIN; the rest still works', (tester) async {
      await start(tester, FakePointsApi()..isAdmin = true..pinSet = false);
      expect(find.byKey(const Key('no-pin')), findsOneWidget);
      await tapKey(tester, 'send');
      expect(find.byType(SendScreen), findsNothing);
      await tester.tap(find.text('Set PIN'));
      await tester.pumpAndSettle();
      expect(find.byType(PinScreen), findsOneWidget);
      await back(tester);
      await tapKey(tester, 'receive');
      expect(find.byType(ReceiveScreen), findsOneWidget);
      await back(tester);

      await tapKey(tester, 'bar-topUp');
      for (final row in ['topup-scan', 'topup-choose']) {
        await tapKey(tester, row);
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(find.byKey(Key(row)), findsOneWidget);
      }
      await tapKey(tester, 'topup-own');
      expect(find.byType(TopUpForm), findsOneWidget);
    });

    testWidgets('a missing permission blocks its tile, tab and row', (tester) async {
      final club = FakeClubApi();
      await start(tester, FakePointsApi()..isAdmin = true..permissions = ['points.view_all'], club: club);
      for (final tile in ['send', 'news']) {
        await tapKey(tester, tile);
        expect(find.byType(HomeScreen), findsOneWidget);
      }
      await tapKey(tester, 'bar-offers');
      expect(whyNot(tester), 'You don\'t have permission to use offers.');
      expect(club.calls.toSet(), {'myProfile'});
      await tapKey(tester, 'bar-topUp');
      expect(find.text('You don\'t have permission to top up members.'), findsOneWidget);
      for (final row in ['topup-scan', 'topup-choose', 'ask-stock']) {
        await tapKey(tester, row);
        expect(find.byKey(Key(row)), findsOneWidget, reason: '$row must not open');
      }
      await tapKey(tester, 'bar-me');
      await tapKey(tester, 'admin');
      expect(find.byType(AdminScreen), findsOneWidget);
    });
  });

  group('who sees what', () {
    List<String> sections(WidgetTester tester) => [
          for (final t in ['My card', 'Points', 'Club', 'Admin', 'Account'])
            if (find.text(t, skipOffstage: false).evaluate().isNotEmpty) t,
        ];

    // Tall enough to have the whole Me page at once.
    void tall(WidgetTester tester) {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('member', (tester) async {
      tall(tester);
      await start(tester, FakePointsApi());
      expect(find.bySemanticsLabel(RegExp('Element: Earth')), findsOneWidget);
      expect(find.byKey(const Key('card-status')), findsNothing);
      await tapKey(tester, 'bar-topUp');
      expect(find.byType(TopUpForm), findsOneWidget);
      expect(find.byKey(const Key('ask-stock')), findsNothing);

      await tapKey(tester, 'bar-me');
      expect(sections(tester), ['My card', 'Points', 'Club', 'Account']);
      expect(find.text('Deep sky'), findsOneWidget);
      expect(find.text('Set'), findsOneWidget);
      expect(find.text('Element: Earth'), findsOneWidget);
      expect(find.text('The name you joined with. Shown when points move.'), findsOneWidget);
      final order = ['change-name', 'card-design', 'history', 'pin', 'me-news', 'me-offers', 'registered-name', 'log-out'];
      final tops = [for (final k in order) tester.getTopLeft(find.byKey(Key(k))).dy];
      expect(tops, [...tops]..sort());
      await tapKey(tester, 'me-offers');
      expect(tester.widget<BottomBar>(find.byType(BottomBar)).current, BarItem.offers);
    });

    testWidgets('admin', (tester) async {
      tall(tester);
      await start(tester, FakePointsApi()..isAdmin = true..stock = 2500);
      expect(find.text('Top-up stock: 2,500 points'), findsOneWidget);
      await tapKey(tester, 'bar-topUp');
      for (final row in ['topup-choose', 'ask-stock', 'topup-own']) {
        expect(find.byKey(Key(row)), findsOneWidget);
      }
      await tapKey(tester, 'topup-scan');
      expect(tester.widget<BottomBar>(find.byType(BottomBar)).current, BarItem.scan);
      expect(camera, findsOneWidget);
      await tapKey(tester, 'bar-me');
      expect(sections(tester), ['My card', 'Points', 'Club', 'Admin', 'Account']);
      expect(find.text('Element: Earth, Admin'), findsOneWidget);
    });

    testWidgets('admin without the right to see members: no empty Admin section', (tester) async {
      tall(tester);
      await start(tester, FakePointsApi()..isAdmin = true..permissions = ['points.send']);
      await tapKey(tester, 'bar-me');
      expect(sections(tester), ['My card', 'Points', 'Club', 'Account']);
    });

    testWidgets('Super Admin', (tester) async {
      tall(tester);
      await start(tester, FakePointsApi()..isAdmin = true..isSuperAdmin = true);
      expect(find.text('Super Admin: your top-ups create new points.'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Element')), findsNothing);
      await tapKey(tester, 'bar-topUp');
      expect(find.byKey(const Key('topup-scan')), findsOneWidget);
      expect(find.byKey(const Key('topup-choose')), findsOneWidget);
      expect(find.byKey(const Key('ask-stock')), findsNothing);
      expect(find.byKey(const Key('topup-own')), findsNothing);
      await tapKey(tester, 'bar-me');
      expect(sections(tester), ['My card', 'Points', 'Club', 'Admin', 'Account']);
      expect(find.text('Super Admin, all elements'), findsOneWidget);
    });
  });
}

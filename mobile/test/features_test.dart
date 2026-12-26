import 'package:anchorclub_mobile/src/bottom_bar.dart';
import 'package:anchorclub_mobile/src/screens/confirm_screen.dart';
import 'package:anchorclub_mobile/src/screens/history_screen.dart';
import 'package:anchorclub_mobile/src/screens/home_screen.dart';
import 'package:anchorclub_mobile/src/screens/receive_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'fake_companies_api.dart';
import 'harness.dart';

const _member = ['points.send', 'news.read', 'companies.use', 'offers.use'];

/// The club's switches (website: Settings > Features). While one is off, the server leaves its permission out.
void main() {
  FakePointsApi without(List<String> off) =>
      FakePointsApi()..permissions = [for (final p in _member) if (!off.contains(p)) p];
  bool shown(String key) => find.byKey(Key(key), skipOffstage: false).evaluate().isNotEmpty;

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('all on: every tile and row is there', (tester) async {
    tall(tester);
    await start(tester, without([]));
    expect([for (final k in ['send', 'receive', 'news', 'offers', 'companies']) shown(k)], everyElement(isTrue));
    await tapKey(tester, 'bar-me');
    expect([for (final k in ['me-news', 'me-offers', 'me-companies', 'me-my-companies']) shown(k)], everyElement(isTrue));
  });

  testWidgets('Member companies off: its rows are gone, and nothing about it is asked', (tester) async {
    tall(tester);
    final companies = FakeCompaniesApi();
    await start(tester, without(['companies.use']), companies: companies);
    expect([shown('companies'), shown('news')], [false, true]);
    await tapKey(tester, 'bar-me');
    expect([shown('me-companies'), shown('me-my-companies'), shown('me-news')], [false, false, true]);
    expect(companies.calls, isEmpty);
  });

  testWidgets('News off: its tile and row are gone, the rest stays', (tester) async {
    tall(tester);
    await start(tester, without(['news.read']));
    expect([for (final k in ['send', 'receive', 'news', 'offers']) shown(k)], [true, true, false, true]);
    await tapKey(tester, 'bar-me');
    expect([shown('me-news'), shown('me-offers')], [false, true]);
  });

  testWidgets('Offers off: gone, and its place in the bar opens History', (tester) async {
    tall(tester);
    final club = FakeClubApi();
    await start(tester, without(['offers.use']), club: club);
    expect(shown('offers'), isFalse);
    expect(find.descendant(of: find.byType(BottomBar), matching: find.text('Offers')), findsNothing);
    await tapKey(tester, 'bar-offers');
    expect(find.byType(HistoryScreen), findsOneWidget);
    await back(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(club.calls.toSet(), {'myProfile'}, reason: 'nothing about offers is asked');
  });

  testWidgets('all off: no empty Club section', (tester) async {
    tall(tester);
    await start(tester, without(['offers.use', 'news.read', 'companies.use']));
    await tapKey(tester, 'bar-me');
    expect(find.text('Club'), findsNothing);
  });

  testWidgets('Points between members off: no Send, but Receive still works for a top-up', (tester) async {
    await start(tester, without(['points.send']));
    expect(shown('send'), isFalse);
    await tapKey(tester, 'receive');
    expect(find.byType(ReceiveScreen), findsOneWidget);
  });

  testWidgets('a feature turned off while the app is open goes after the next refresh, and comes back', (tester) async {
    final api = without([]);
    await start(tester, api);
    await tapKey(tester, 'bar-offers');
    api.permissions = ['news.read'];
    await tapKey(tester, 'bar-home');
    await tester.fling(find.byKey(const PageStorageKey('home-list')), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect([shown('send'), shown('news'), shown('offers')], [false, true, false]);
    api.permissions = _member;
    await tester.fling(find.byKey(const PageStorageKey('home-list')), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect([shown('send'), shown('news'), shown('offers')], [true, true, true]);
  });

  group('scanning another member\'s Receive code while sending is off', () {
    Map<String, dynamic> scanned({required bool topUp}) => {
          'ok': true, 'action': 'pay', 'amount': 400, 'other': 'Bob (Earth Card ID No. 00000002)', 'needs_pin': true,
          'can_top_up': topUp, 'stock': 1000, 'is_super_admin': false, 'can_send': false,
        };
    const code = 'ACPT1.abcdefghijklmnopqrstuvwxyz012345';

    testWidgets('a member is told before the PIN', (tester) async {
      final api = without(['points.send'])..scanned = scanned(topUp: false);
      await tester.pumpWidget(wrap(api, const ConfirmScreen(code: code)));
      await tester.pumpAndSettle();
      expect(find.text('Sending points to other members is turned off by the club for now.'), findsOneWidget);
      expect(find.byKey(const Key('pin')), findsNothing);
      expect(api.calls, ['preview']);
    });

    testWidgets('an admin can only top up', (tester) async {
      final api = FakePointsApi()..isAdmin = true..stock = 1000..scanned = scanned(topUp: true);
      await tester.pumpWidget(wrap(api, const ConfirmScreen(code: code)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('topup-or-pay')), findsNothing);
      expect(find.text('Top up 400 points'), findsWidgets);
      expect(find.byKey(const Key('pin')), findsOneWidget);
    });
  });
}

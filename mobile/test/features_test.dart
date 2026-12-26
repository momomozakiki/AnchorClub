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
import 'fake_rewards_api.dart';
import 'harness.dart';

const _member = ['points.send', 'news.read', 'companies.use', 'offers.use', 'rewards.use', 'partner_offers.use'];
const _rewards = ['rewards.use', 'partner_offers.use'];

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
    expect([for (final k in ['send', 'receive', 'news', 'offers', 'companies', 'rewards']) shown(k)], everyElement(isTrue));
    await tapKey(tester, 'bar-me');
    expect([for (final k in ['me-news', 'me-offers', 'me-companies', 'me-my-companies', 'me-rewards']) shown(k)], everyElement(isTrue));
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

  testWidgets('My offers off: its tile is gone, and the tab has only swapping points', (tester) async {
    tall(tester);
    final club = FakeClubApi();
    await start(tester, without(['offers.use']), club: club);
    expect([shown('offers'), shown('rewards')], [false, true]);
    await tapKey(tester, 'bar-offers');
    expect([shown('offer-part'), shown('rewards-balance')], [false, true]);
    expect(club.calls.toSet(), {'myProfile'}, reason: 'nothing about promo codes is asked');
  });

  testWidgets('both kinds of rewards off: only the promo codes are left', (tester) async {
    tall(tester);
    final rewards = FakeRewardsApi();
    await start(tester, without(_rewards), rewards: rewards);
    expect([shown('offers'), shown('rewards')], [true, false]);
    await tapKey(tester, 'bar-offers');
    expect([shown('offer-part'), shown('rewards-balance')], [false, false]);
    expect(rewards.calls, isEmpty);
    await tapKey(tester, 'bar-me');
    expect([shown('me-rewards'), shown('me-counter')], [false, false]);
  });

  testWidgets('both off, but one is still to use: the member keeps the way to it', (tester) async {
    tall(tester);
    final rewards = FakeRewardsApi()
      ..club = false
      ..partners = false
      ..claims = [{'id': 'k1', 'code': 'ABCDEFGH', 'title': 'Club umbrella', 'points': 800, 'state': 'open', 'use_by': '2027-01-25'}];
    await start(tester, without(['offers.use', ..._rewards]), rewards: rewards);
    expect(find.text('You have 1 reward ready to use'), findsOneWidget);
    await tapKey(tester, 'bar-offers');
    expect(find.textContaining('What you already have can still be used'), findsOneWidget);
    await tapKey(tester, 'claim-k1');
    expect(find.text('ABCD-EFGH'), findsOneWidget);
  });

  testWidgets('one switch off hides only its own part', (tester) async {
    tall(tester);
    final rewards = FakeRewardsApi()..partners = false;
    await start(tester, without(['partner_offers.use']), rewards: rewards);
    await tapKey(tester, 'rewards');
    expect([shown('reward-r1'), shown('reward-r2')], [true, false]);
    expect([find.text('From the club').evaluate().length, find.text('From partners').evaluate().length], [1, 0]);
  });

  testWidgets('all offers off: gone, and their place in the bar opens History', (tester) async {
    tall(tester);
    final club = FakeClubApi();
    await start(tester, without(['offers.use', ..._rewards]), club: club);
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
    await start(tester, without(['offers.use', 'news.read', 'companies.use', ..._rewards]));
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

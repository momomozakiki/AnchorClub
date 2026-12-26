import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/companies_api.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/rewards_api.dart';
import 'package:anchorclub_mobile/src/screens/confirm_screen.dart';
import 'package:anchorclub_mobile/src/screens/counter_screen.dart';
import 'package:anchorclub_mobile/src/screens/login_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'fake_companies_api.dart';
import 'fake_rewards_api.dart';
import 'harness.dart';

/// A small phone with large text. A part that doesn't fit throws, which fails the test.
void smallPhone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(360, 640)
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

FakeClubApi club() => FakeClubApi()
  ..displayName = 'Muhammad Hafizuddin bin Abdull'
  ..posts = [const NewsPost(title: 'A rather long title for a small phone screen', body: 'https://example.com/a-long-address', pinned: true)]
  ..codes = [const Offer(id: 'o1', code: 'LONGTESTCODE2026', description: 'A test offer with a longer text', discount: r'$1000.00')];

FakePointsApi person(String role) => FakePointsApi()
  ..balance = 123456789
  ..stock = 987654321
  ..isAdmin = role != 'member'
  ..isSuperAdmin = role == 'super';

void main() {
  for (final role in ['member', 'admin', 'super']) {
    testWidgets('$role: everything fits on a small phone with large text', (tester) async {
      smallPhone(tester);
      final handle = tester.ensureSemantics();
      await start(tester, person(role), club: club());
      for (final tab in ['home', 'topUp', 'scan', 'offers', 'me']) {
        await tapKey(tester, 'bar-$tab');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: tab);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: tab);
      }
      Future<void> visit(String tab, List<String> keys) async {
        for (final key in keys) {
          await tapKey(tester, 'bar-$tab');
          await tapKey(tester, key);
          expect(find.byKey(const Key('bar-home')).hitTestable(), findsNothing, reason: '$key opened nothing');
          await back(tester);
        }
      }

      await visit('home', ['send', 'receive', 'news', 'see-all']);
      await visit('me', ['change-name', 'card-design', 'history', 'pin', 'log-out', if (role != 'member') 'admin']);
      await visit('topUp', role == 'member' ? ['make'] : ['topup-choose', if (role == 'admin') ...['ask-stock', 'topup-own']]);
      handle.dispose();
    });
  }

  testWidgets('member companies: every screen fits', (tester) async {
    smallPhone(tester);
    final handle = tester.ensureSemantics();
    final long = Company(
      id: 'c9',
      name: 'Muhammad Hafizuddin Import Export and Logistics Services Private Limited',
      fields: const ['construction', 'food', 'legal'],
      about: 'Words about the company. ' * 30,
      services: [for (var i = 0; i < 10; i++) (name: 'A service with quite a long name number $i', about: 'More words ' * 10)],
      area: 'Singapore, Malaysia, Indonesia, Vietnam, Thailand and the Philippines',
      contactName: 'Muhammad Hafizuddin bin Abdullah',
      phone: '+65 8111 0001',
      whatsapp: '+65 8111 0002',
      email: 'a.very.long.address.for.a.company@a-very-long-domain-name-for-a-company.example',
      website: 'https://www.a-very-long-domain-name-for-a-company.example/with/a/long/path/to/a/page',
    );
    final companies = FakeCompaniesApi()
      ..companies = [long]
      ..own = [
        OwnCompany(id: 'c9', live: long, draft: long, state: CompanyState.returned, note: 'Please change the words. ' * 8),
      ];
    Future<void> check(String screen) async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: screen);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: screen);
    }

    await start(tester, FakePointsApi()..permissions = ['companies.use'], club: club(), companies: companies);
    await tapKey(tester, 'companies');
    await check('list');
    await tapKey(tester, 'company-c9');
    await check('one company');
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await tester.pumpAndSettle();
    await check('one company, lower part');
    await back(tester);
    await tapKey(tester, 'my-companies');
    await check('my companies');
    await tapKey(tester, 'edit-c9');
    await check('form');
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -20000));
    await tester.pumpAndSettle();
    await check('form, lower part');
    handle.dispose();
  });

  testWidgets('rewards: every screen fits', (tester) async {
    smallPhone(tester);
    final handle = tester.ensureSemantics();
    final long = Reward(
      id: 'r9',
      title: 'Ten percent off a complete kitchen renovation with everything in it, yes really',
      about: 'Words about it. ' * 40,
      howToUse: 'Show the code before you pay. ' * 8,
      points: 123456789,
      partner: 'Muhammad Hafizuddin Import Export and Logistics Services Private Limited',
      partnerAbout: 'An address with many words. ' * 8,
      left: 5,
      perMember: 3,
      mineLeft: 3,
      useBy: '2027-01-25',
    );
    final rewards = FakeRewardsApi()
      ..balance = 987654321
      ..counter = true
      ..rewards = [long, umbrella];
    Future<void> check(String screen) async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: screen);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: screen);
    }

    Future<void> down() async {
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -5000));
      await tester.pumpAndSettle();
    }

    await start(tester, FakePointsApi()..permissions = ['offers.use', 'rewards.use', 'partner_offers.use'], club: club(), rewards: rewards);
    await tapKey(tester, 'rewards');
    await check('list');
    await tapKey(tester, 'reward-r9');
    await check('one reward');
    await down();
    await check('one reward, lower part');
    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tapKey(tester, 'swap');
    await check('its code');
    await down();
    await check('its code, lower part');
    await tester.pumpWidget(wrap(FakePointsApi(), const CounterScreen(code: 'ABCDEFG2'), rewards: rewards));
    await tester.pumpAndSettle();
    await check('counter');
    await tapKey(tester, 'counter-confirm');
    await tester.pumpWidget(wrap(FakePointsApi(), const CounterScreen(), rewards: rewards, key: const Key('typed')));
    await tester.pumpAndSettle();
    await check('counter, typed');
    handle.dispose();
  });

  testWidgets('Log in and Confirm fit too', (tester) async {
    smallPhone(tester);
    await tester.pumpWidget(wrap(FakePointsApi(), LoginScreen(signIn: (_, _) async => 'No')));
    await tester.pumpAndSettle();
    final api = FakePointsApi()
      ..isAdmin = true
      ..stock = 9000000
      ..reasonList = [const PointReason('Bought from a partner or member company, or another long reason')]
      ..scanned = {
        'ok': true, 'action': 'pay', 'amount': 5000000, 'other': 'Muhammad Hafizuddin bin Abdullah (Earth Card ID No. 00000002)',
        'can_top_up': true, 'stock': 9000000, 'note': 'x' * 50,
      };
    await tester.pumpWidget(wrap(api, const ConfirmScreen(code: 'ACPT1.abcdefghijklmnopqrstuvwxyz012345')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('pin')), 100, scrollable: find.byType(Scrollable).first);
    await tapKey(tester, 'reason');
    await tester.tap(find.textContaining('Bought from').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tapKey(tester, 'confirm');
    expect(find.byKey(const Key('confirm-result')), findsOneWidget);
  });
}

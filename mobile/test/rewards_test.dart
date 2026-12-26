import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/qr_payload.dart';
import 'package:anchorclub_mobile/src/rewards_api.dart';
import 'package:anchorclub_mobile/src/screens/confirm_screen.dart';
import 'package:anchorclub_mobile/src/screens/counter_screen.dart';
import 'package:anchorclub_mobile/src/screens/pin_screen.dart';
import 'package:anchorclub_mobile/src/screens/reward_screen.dart';
import 'package:anchorclub_mobile/src/screens/voucher_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_rewards_api.dart';
import 'harness.dart';

const _all = ['points.send', 'news.read', 'companies.use', 'offers.use', 'rewards.use', 'partner_offers.use'];
FakePointsApi member() => FakePointsApi()..permissions = _all;

void main() {
  bool shown(String key) => find.byKey(Key(key), skipOffstage: false).evaluate().isNotEmpty;
  Future<void> yes(WidgetTester tester) async {
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
  }

  Future<void> swap(WidgetTester tester, String id, {String pin = '135790'}) async {
    if (find.byType(RewardScreen).evaluate().isEmpty) await tapKey(tester, 'reward-$id');
    if (!shown('pin')) await tester.scrollUntilVisible(find.byKey(const Key('pin')), 200, scrollable: find.byType(Scrollable).last);
    await tester.enterText(find.byKey(const Key('pin')), pin);
    await tapKey(tester, 'swap');
  }

  group('codes and days', () {
    test('a reward\'s code', () {
      expect(parseRewardQr('ACRW1.ABCDEFGH'), 'ABCDEFGH');
      for (final bad in ['ACRW1.ABCDEFG', 'ACRW1.ABCDEFG0', 'ABCDEFGH', 'https://example.com', null]) {
        expect(parseRewardQr(bad), isNull, reason: '$bad');
      }
      expect(parsePointsQr('ACRW1.ABCDEFGH'), isNull);
    });
    test('days', () {
      expect(dayText('2027-01-05'), '5 Jan 2027');
      expect(dayText('soon'), 'soon');
    });
    test('why not', () {
      expect([umbrella.whyNot(800), umbrella.whyNot(799)], [null, 'You need 1 more points']);
      expect(const Reward(id: '', title: '', points: 1, left: 0).whyNot(5), 'None left');
      expect(const Reward(id: '', title: '', points: 1, perMember: 1, mineLeft: 0).whyNot(5), 'You\'ve had this one');
    });
  });

  group('swapping', () {
    testWidgets('list, details, PIN, then the code; back is the list with the new balance', (tester) async {
      final rewards = FakeRewardsApi();
      await start(tester, member(), rewards: rewards);
      await tapKey(tester, 'rewards');
      await swap(tester, 'r1');
      expect(rewards.calls, contains('swap:r1:1'));
      expect(find.byType(VoucherScreen), findsOneWidget);
      expect(find.text('ABCD-EFG2'), findsOneWidget);
      await back(tester);
      expect(find.byType(RewardScreen), findsNothing);
      expect(find.text('You have 200 points.'), findsOneWidget);
      expect(find.text('Ready to use'), findsOneWidget);
    });

    testWidgets('a lost answer: the retry uses the same key and costs nothing more, also after leaving', (tester) async {
      final rewards = FakeRewardsApi()..loseNextReply = true;
      await start(tester, member(), rewards: rewards);
      await tapKey(tester, 'rewards');
      await swap(tester, 'r2');
      expect(shown('unsure'), isTrue);
      expect(rewards.balance, 700);
      await back(tester);
      expect(find.text('Ready to use'), findsOneWidget, reason: 'it worked, so it is there');
      await swap(tester, 'r2');
      expect(find.byType(VoucherScreen), findsOneWidget);
      expect(rewards.balance, 700);
      expect(rewards.keys.toSet().length, 1);
      await back(tester);
      await swap(tester, 'r2'); // on purpose, a second one
      expect(rewards.balance, 400);
      expect(rewards.keys.toSet().length, 2);
    });

    testWidgets('a wrong PIN stays here; a changed price goes back to the list', (tester) async {
      final rewards = FakeRewardsApi();
      await start(tester, member(), rewards: rewards);
      await tapKey(tester, 'rewards');
      await swap(tester, 'r1', pin: '111111');
      expect(find.text('Wrong PIN. 4 tries left.'), findsOneWidget);
      expect(find.byType(RewardScreen), findsOneWidget);
      rewards.rewards = [const Reward(id: 'r1', rev: 2, title: 'Club umbrella', points: 900)];
      await swap(tester, 'r1');
      expect(find.byType(RewardScreen), findsNothing);
      expect(find.text('900 points'), findsOneWidget);
      expect(rewards.balance, 1000);
    });

    testWidgets('too few points, or no PIN: said before anything is asked', (tester) async {
      final api = member()..pinSet = false;
      final rewards = FakeRewardsApi()..balance = 500;
      await start(tester, api, rewards: rewards);
      await tapKey(tester, 'rewards');
      expect(find.text('You need 300 more points'), findsOneWidget);
      await tapKey(tester, 'reward-r1');
      expect([shown('why-not'), shown('pin')], [true, false]);
      await back(tester);
      await tapKey(tester, 'reward-r2');
      expect([shown('no-pin'), shown('pin')], [true, false]);
      await tester.tap(find.text('Set points PIN'));
      await tester.pumpAndSettle();
      expect(find.byType(PinScreen), findsOneWidget);
      api.pinSet = true;
      await back(tester);
      await swap(tester, 'r2');
      expect(find.byType(VoucherScreen), findsOneWidget);
    });
  });

  group('what the member has', () {
    testWidgets('cancel a club reward: asks first, points back', (tester) async {
      final rewards = FakeRewardsApi();
      await start(tester, member(), rewards: rewards);
      await tapKey(tester, 'rewards');
      await swap(tester, 'r1');
      expect(shown('use-now'), isFalse, reason: 'staff confirm a club reward');
      await tapKey(tester, 'cancel-claim');
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(rewards.calls, isNot(contains('cancel:k1')));
      await tapKey(tester, 'cancel-claim');
      await yes(tester);
      expect(find.text('You got 800 points back.'), findsOneWidget);
      expect(rewards.balance, 1000);
      expect(shown('cancel-claim'), isFalse);
    });

    testWidgets('Use now for a partner offer, also when the answer is lost', (tester) async {
      final rewards = FakeRewardsApi();
      await start(tester, member(), rewards: rewards);
      await tapKey(tester, 'rewards');
      await swap(tester, 'r2');
      expect(shown('cancel-claim'), isFalse);
      rewards.loseNextReply = true;
      await tapKey(tester, 'use-now');
      await yes(tester);
      expect(shown('voucher-state'), isTrue, reason: 'asked again how it stands');
      expect(shown('voucher-code'), isFalse);
    });
  });

  group('at the counter', () {
    FakeRewardsApi counter() => FakeRewardsApi()
      ..counter = true
      ..claims = [{'id': 'k1', 'code': 'ABCDEFGH', 'title': 'Club umbrella', 'points': 800, 'state': 'open', 'use_by': '2027-01-25'}];

    testWidgets('scan: shows what it is and whose, confirms once', (tester) async {
      final rewards = counter();
      late void Function(String) feed;
      await start(tester, member(), rewards: rewards, scanner: (onCode) {
        feed = onCode;
        return const FakeCamera();
      });
      Future<void> scan() async {
        await tapKey(tester, 'bar-scan');
        feed('ACRW1.ABCDEFGH');
        await tester.pumpAndSettle();
      }

      await scan();
      expect(find.byType(CounterScreen), findsOneWidget);
      expect(find.byType(ConfirmScreen), findsNothing);
      expect(find.text('Bob (Earth Card ID No. 00000002)'), findsOneWidget);
      expect(rewards.calls, isNot(contains('confirm:ABCDEFGH')), reason: 'looking changes nothing');
      await tapKey(tester, 'counter-confirm');
      expect(shown('counter-done'), isTrue);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await scan();
      expect(find.textContaining('Already used'), findsOneWidget);
      expect(shown('counter-confirm'), isFalse);
    });

    testWidgets('a lost answer shows that it is used', (tester) async {
      final rewards = counter()..loseNextReply = true;
      await tester.pumpWidget(wrap(member(), const CounterScreen(code: 'ABCDEFGH'), rewards: rewards));
      await tester.pumpAndSettle();
      await tapKey(tester, 'counter-confirm');
      expect(find.textContaining('Already used'), findsOneWidget);
    });

    testWidgets('typed, from Me, also while points can\'t move', (tester) async {
      await start(tester, member()..transfersOn = false, rewards: counter());
      await tapKey(tester, 'bar-me');
      await tapKey(tester, 'me-counter');
      await tester.enterText(find.byKey(const Key('counter-code')), 'nothing');
      await tapKey(tester, 'counter-look');
      expect(find.textContaining('No reward has this code'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('counter-code')), 'abcd-efgh');
      await tapKey(tester, 'counter-look');
      await tapKey(tester, 'counter-confirm');
      expect(shown('counter-done'), isTrue);
      await back(tester);
      await tapKey(tester, 'bar-scan');
      expect(find.byType(FakeCamera), findsOneWidget);
    });
  });

  testWidgets('before the database step: no rewards anywhere, and no error', (tester) async {
    await start(tester, FakePointsApi()..permissions = ['points.send', 'news.read', 'offers.use'], rewards: FakeRewardsApi()..missing = true);
    expect([shown('rewards'), shown('offers')], [false, true]);
    await tapKey(tester, 'bar-offers');
    expect(shown('offer-part'), isFalse);
  });

  group('giving points for a reason', () {
    final list = [const PointReason('Helped the club', usualPoints: 50), const PointReason('Came to a club event')];
    FakePointsApi admin() => FakePointsApi()
      ..isAdmin = true
      ..stock = 1000
      ..reasonList = list
      ..scanned = {'ok': true, 'action': 'pay', 'amount': 400, 'other': 'Bob', 'can_top_up': true, 'stock': 1000};
    const screen = ConfirmScreen(code: 'ACPT1.abcdefghijklmnopqrstuvwxyz012345');

    Future<void> choose(WidgetTester tester, String key, String label) async {
      await tapKey(tester, key);
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    testWidgets('scanned: a reason must be chosen; paying from my own points needs none', (tester) async {
      final api = admin();
      await tester.pumpWidget(wrap(api, screen));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pin')), '135790');
      await tapKey(tester, 'confirm');
      expect(find.text('Choose a reason.'), findsOneWidget);
      expect(api.calls, ['preview']);
      await choose(tester, 'reason', 'Came to a club event');
      await tapKey(tester, 'confirm');
      expect(api.calls.last, 'topupPay:Came to a club event');

      final other = admin();
      await tester.pumpWidget(wrap(other, screen, key: const Key('second')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay from my points'));
      await tester.pumpAndSettle();
      expect(shown('reason'), isFalse);
      await tester.enterText(find.byKey(const Key('pin')), '135790');
      await tapKey(tester, 'confirm');
      expect(other.calls.last, 'pay');
    });

    testWidgets('scanned: the list couldn\'t load, then does', (tester) async {
      final api = admin()..reasonsDown = true;
      await tester.pumpWidget(wrap(api, screen));
      await tester.pumpAndSettle();
      expect(find.textContaining('Couldn\'t load the reasons'), findsOneWidget);
      api.reasonsDown = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(shown('reason'), isTrue);
    });

    testWidgets('from the member list: chosen to give, typed to take back', (tester) async {
      final api = admin();
      await start(tester, api);
      Future<void> open() async {
        await tapKey(tester, 'bar-topUp');
        await tapKey(tester, 'topup-choose');
        await tester.tap(find.textContaining('Alice'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Top up from my stock'));
        await tester.pumpAndSettle();
      }

      await open();
      await choose(tester, 'adjust-reason', 'Helped the club');
      expect(find.widgetWithText(TextField, '50'), findsOneWidget, reason: 'the usual points');
      await tester.enterText(find.byKey(const Key('adjust-pin')), '135790');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(api.calls.last, 'adjust:50:Helped the club');
      await back(tester);
      await open();
      await tester.tap(find.text('Take back'));
      await tester.pumpAndSettle();
      expect(shown('adjust-reason'), isFalse);
      await tester.enterText(find.widgetWithText(TextField, 'Points'), '20');
      await tester.enterText(find.widgetWithText(TextField, 'Reason (required)'), 'Typed twice');
      await tester.enterText(find.byKey(const Key('adjust-pin')), '135790');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(api.calls.last, 'adjust:-20:Typed twice');
    });
  });
}

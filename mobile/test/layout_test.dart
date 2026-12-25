import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/screens/confirm_screen.dart';
import 'package:anchorclub_mobile/src/screens/login_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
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

  testWidgets('Log in and Confirm fit too', (tester) async {
    smallPhone(tester);
    await tester.pumpWidget(wrap(FakePointsApi(), LoginScreen(signIn: (_, _) async => 'No')));
    await tester.pumpAndSettle();
    final api = FakePointsApi()
      ..isAdmin = true
      ..stock = 9000000
      ..scanned = {
        'ok': true, 'action': 'pay', 'amount': 5000000, 'other': 'Muhammad Hafizuddin bin Abdullah (Earth Card ID No. 00000002)',
        'can_top_up': true, 'stock': 9000000, 'note': 'x' * 50,
      };
    await tester.pumpWidget(wrap(api, const ConfirmScreen(code: 'ACPT1.abcdefghijklmnopqrstuvwxyz012345')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('pin')), 100, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tapKey(tester, 'confirm');
    expect(find.byKey(const Key('confirm-result')), findsOneWidget);
  });
}

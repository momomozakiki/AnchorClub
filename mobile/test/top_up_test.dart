import 'package:anchorclub_mobile/src/code_view.dart';
import 'package:anchorclub_mobile/src/screens/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'harness.dart';

Future<void> openTopUp(WidgetTester tester, FakePointsApi api) async {
  await start(tester, api);
  await tapKey(tester, 'bar-topUp');
}

void main() {
  testWidgets('code, then success with the new balance, then Home', (tester) async {
    final api = FakePointsApi();
    await openTopUp(tester, api);
    await tapKey(tester, 'chip-1000');
    await tester.enterText(find.byKey(const Key('note')), 'Dinner');
    await tapKey(tester, 'make');
    expect(find.text('Top up 1,000 points'), findsOneWidget);
    expect(find.textContaining('Show this to a club admin'), findsOneWidget);

    api.codes['code-1']!['status'] = 'used';
    api.balance = 2000;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('+1,000 points'), findsOneWidget);
    expect(find.text('New balance: 2,000 points'), findsOneWidget);
    expect(find.textContaining('admin'), findsNothing, reason: 'a member could have paid it');

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('2,000 points'), findsOneWidget);
  });

  testWidgets('success without a connection never shows an old balance as new', (tester) async {
    final api = FakePointsApi();
    await openTopUp(tester, api);
    await tapKey(tester, 'make');
    api.codes['code-1']!['status'] = 'used';
    api.offline = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('+500 points'), findsOneWidget);
    expect(find.textContaining('Couldn\'t read your new balance'), findsOneWidget);
  });

  testWidgets('amounts above the limit are not offered, or accepted when typed', (tester) async {
    final api = FakePointsApi()..maxPerTransfer = 1000;
    await openTopUp(tester, api);
    for (final n in [100, 200, 500, 1000]) {
      expect(find.byKey(Key('chip-$n')), findsOneWidget);
    }
    expect(find.byKey(const Key('chip-2000')), findsNothing);
    expect(find.byKey(const Key('chip-5000')), findsNothing);
    await tester.enterText(find.byKey(const Key('amount')), '1,001');
    await tapKey(tester, 'make');
    expect(find.text('You can top up at most 1,000 points at a time.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('amount')), '1.5');
    await tapKey(tester, 'make');
    expect(api.calls, isNot(contains('createRequest')));
  });

  testWidgets('a code made on a dropped try is cancelled, not shown', (tester) async {
    final api = FakePointsApi()..dropNextCreate = true;
    await openTopUp(tester, api);
    await tapKey(tester, 'make');
    expect(api.calls, contains('cancel:code-1'));
    expect(find.byType(CodeView), findsNothing);
    expect(find.text('The connection dropped. Please make the code again.'), findsOneWidget);
  });

  testWidgets('a code used in its last seconds is not called expired', (tester) async {
    final api = FakePointsApi();
    api.codes['c'] = {'status': 'used'};
    var used = 0;
    await tester.pumpWidget(wrap(
      api,
      Scaffold(
        body: SingleChildScrollView(
          child: CodeView(
            codeId: 'c',
            qr: 'ACPT1.x',
            expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
            headline: '',
            explain: '',
            pollEvery: const Duration(minutes: 1),
            onUsed: () => used++,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(used, 1);
    expect(find.textContaining('expired'), findsNothing);
  });

  testWidgets('leaving the tab starts again at 500', (tester) async {
    await openTopUp(tester, FakePointsApi());
    await tester.enterText(find.byKey(const Key('amount')), '777');
    await tapKey(tester, 'bar-home');
    await tapKey(tester, 'bar-topUp');
    expect(tester.widget<TextField>(find.byKey(const Key('amount'))).controller!.text, '500');
  });
}

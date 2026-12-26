import 'package:anchorclub_mobile/src/screens/home_screen.dart';
import 'package:anchorclub_mobile/src/screens/new_password_screen.dart';
import 'package:anchorclub_mobile/src/screens/two_step_screen.dart';
import 'package:anchorclub_mobile/src/two_step.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'harness.dart';

/// Staff with two-step login: the code after the password, a lost phone, and going on as a member.
void main() {
  const code = TwoStep(on: true, setUp: true, done: false, due: 'code');
  const done = TwoStep(on: true, setUp: true, done: true);

  Future<void> open(WidgetTester tester, FakeAuth auth, FakeClubApi club, [Size size = const Size(412, 892)]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(FakePointsApi(), club: club, auth: auth));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('two-step-code')), text);
    await tapKey(tester, 'two-step-go');
  }

  testWidgets('the code opens the app', (tester) async {
    final club = FakeClubApi()..twoStep = code;
    final auth = FakeAuth(signedIn: true)..onRightCode = () => club.twoStep = done;
    await open(tester, auth, club);
    expect(find.byType(TwoStepScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    await type(tester, '12345');
    expect(find.text('Type the 6 digits from the app.'), findsOneWidget);
    expect(auth.codes, isEmpty);
    await type(tester, '999999');
    expect(find.text('Wrong code. Type the newest 6 digits.'), findsOneWidget);
    await type(tester, '123 456');
    expect(auth.codes, ['999999', '123456']);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('not now: the app opens as for a member, and Me asks again', (tester) async {
    await open(tester, FakeAuth(signedIn: true), FakeClubApi()..twoStep = code);
    await tapKey(tester, 'two-step-later');
    expect(find.byType(HomeScreen), findsOneWidget);
    await tester.tap(find.text('Me'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'two-step');
    expect(find.byType(TwoStepScreen), findsOneWidget);
  });

  testWidgets('a lost phone: a recovery code, then the app says where to set up the new one', (tester) async {
    final club = FakeClubApi()..twoStep = code;
    await open(tester, FakeAuth(signedIn: true), club);
    await tapKey(tester, 'two-step-lost');
    await type(tester, 'nonsense');
    expect(find.textContaining('looks like'), findsOneWidget);
    await type(tester, 'ABCD 9999');
    expect(find.textContaining('wrong or was used'), findsOneWidget);
    await type(tester, 'abcd2345');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.textContaining('Your old phone is removed'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tester.tap(find.text('Me'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('two-step')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Set it up on the website'), findsOneWidget);
  });

  testWidgets('a temporary password: the code first, without a way round, then the new password', (tester) async {
    final club = FakeClubApi()
      ..twoStep = code
      ..mustChangePassword = true;
    final auth = FakeAuth(signedIn: true)..onRightCode = () => club.twoStep = done;
    await open(tester, auth, club);
    expect(find.byType(TwoStepScreen), findsOneWidget);
    expect(find.byKey(const Key('two-step-later')), findsNothing);
    await type(tester, '123456');
    expect(find.byType(NewPasswordScreen), findsOneWidget);
  });

  testWidgets('members and staff without it see nothing of it', (tester) async {
    await open(tester, FakeAuth(signedIn: true), FakeClubApi()..twoStep = const TwoStep(on: true, setUp: false, done: false));
    expect(find.byType(HomeScreen), findsOneWidget);
    await tester.tap(find.text('Me'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('two-step')), findsNothing);
  });

  testWidgets('it fits a small phone with large letters', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, FakeAuth(signedIn: true), FakeClubApi()..twoStep = code, const Size(320, 568));
    await tapKey(tester, 'two-step-lost');
    expect(tester.takeException(), isNull);
  });

  test('when it asks', () {
    bool asks(TwoStep t, {bool must = false, bool later = false}) => t.asks(mustChangePassword: must, later: later);
    const off = TwoStep(on: false, setUp: true, done: false);
    expect([asks(code), asks(done), asks(off), asks(code, later: true)], [true, false, false, false]);
    expect([asks(code, must: true, later: true), asks(off, must: true), asks(done, must: true)], [true, true, false]);
  });

  test('what the server says', () {
    expect(TwoStep.parse({'ok': true, 'staff': false}), isNull);
    expect(TwoStep.parse(null), isNull);
    final t = TwoStep.parse({'ok': true, 'staff': true, 'on': true, 'set_up': true, 'done': false, 'due': 'code'})!;
    expect([t.on, t.setUp, t.done, t.due], [true, true, false, 'code']);
  });

  test('what was typed', () {
    expect(['123456', ' 123 456', '12345', '12345a6'].map(cleanCode), ['123456', '123456', null, null]);
    expect(['abcd-2345', 'ABCO-2345', '123456'].map(cleanRecoveryCode), ['ABCD-2345', null, null]);
  });
}

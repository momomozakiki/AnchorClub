import 'package:anchorclub_mobile/src/bottom_bar.dart';
import 'package:anchorclub_mobile/src/screens/home_screen.dart';
import 'package:anchorclub_mobile/src/screens/login_screen.dart';
import 'package:anchorclub_mobile/src/screens/new_password_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'harness.dart';

/// After an admin resets a password, the member chooses their own before anything else.
void main() {
  Future<void> open(WidgetTester tester, FakeAuth auth, FakeClubApi club) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(FakePointsApi(), club: club, auth: auth));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String text) => tester.enterText(find.byKey(Key(key)), text);

  testWidgets('just logged in: only the new password is asked, then the app opens', (tester) async {
    final auth = FakeAuth();
    final club = FakeClubApi()..mustChangePassword = true;
    await open(tester, auth, club);
    await type(tester, 'email', 'ali@demo.test');
    await type(tester, 'password', 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.byType(NewPasswordScreen), findsOneWidget);
    expect([find.byType(HomeScreen).evaluate(), find.byType(BottomBar).evaluate()], [isEmpty, isEmpty]);
    expect(find.byKey(const Key('temporary')), findsNothing);
    await type(tester, 'new-password', 'my-own-pass');
    await type(tester, 'again', 'my-own-pass');
    club.mustChangePassword = false;
    await tapKey(tester, 'save-password');
    expect(auth.passwordChanges, [('secret', 'my-own-pass')]);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('already logged in: the temporary password is asked too', (tester) async {
    final auth = FakeAuth(signedIn: true);
    await open(tester, auth, FakeClubApi()..mustChangePassword = true);
    await type(tester, 'new-password', 'my-own-pass');
    await type(tester, 'again', 'my-own-pass');
    await tapKey(tester, 'save-password');
    expect(find.text('Please enter the temporary password.'), findsOneWidget);
    expect(auth.passwordChanges, isEmpty);
    await type(tester, 'temporary', 'Temp-1234');
    auth.refuseChange = 'The temporary password is wrong.';
    await tapKey(tester, 'save-password');
    expect(find.text('The temporary password is wrong.'), findsOneWidget);
    expect(find.byType(NewPasswordScreen), findsOneWidget);
  });

  testWidgets('there is no way round it but logging out', (tester) async {
    await open(tester, FakeAuth(signedIn: true), FakeClubApi()..mustChangePassword = true);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('a reset while the app is open is noticed at the next refresh', (tester) async {
    final club = FakeClubApi();
    await open(tester, FakeAuth(signedIn: true), club);
    expect(find.byType(HomeScreen), findsOneWidget);
    club.mustChangePassword = true;
    await tapKey(tester, 'receive');
    await back(tester);
    expect(find.byType(NewPasswordScreen), findsOneWidget);
  });

  test('the same rules as the website', () {
    expect(newPasswordProblem('', 'abcdefgh', 'abcdefgh'), isNotNull);
    expect(newPasswordProblem('old', 'short', 'short'), contains('8 characters'));
    expect(newPasswordProblem('abcdefgh', 'abcdefgh', 'abcdefgh'), contains('different'));
    expect(newPasswordProblem('old', 'abcdefgh', 'abcdefgi'), contains('match'));
    expect(newPasswordProblem('old', 'abcdefgh', 'abcdefgh'), isNull);
  });
}

import 'dart:async';

import 'package:anchorclub_mobile/main.dart';
import 'package:anchorclub_mobile/src/app_scope.dart';
import 'package:anchorclub_mobile/src/chat/chat_hub.dart';
import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/companies_api.dart';
import 'package:anchorclub_mobile/src/introductions_api.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/rewards_api.dart';
import 'package:anchorclub_mobile/src/screens/scan_screen.dart';
import 'package:anchorclub_mobile/src/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_club_api.dart';
import 'fake_companies_api.dart';
import 'fake_introductions_api.dart';
import 'fake_rewards_api.dart';

class FakeAuth implements AuthGate {
  FakeAuth({bool signedIn = false}) : _in = signedIn;
  final _ctrl = StreamController<bool>.broadcast();
  bool _in;

  @override
  bool get signedIn => _in;

  @override
  Stream<bool> get changes => _ctrl.stream;

  @override
  Future<String?> signIn(String email, String password) async {
    if (password != 'secret') return 'Invalid login credentials';
    _in = true;
    _ctrl.add(true);
    return null;
  }

  /// What changePassword was asked, and what it answers.
  final passwordChanges = <(String, String)>[];
  String? refuseChange;

  @override
  Future<String?> changePassword(String current, String next) async {
    passwordChanges.add((current, next));
    return refuseChange;
  }

  /// The codes that were typed, and the one that is right.
  final codes = <String>[];
  String rightCode = '123456';
  void Function()? onRightCode;

  @override
  Future<String?> verifyCode(String code) async {
    codes.add(code);
    if (code != rightCode) return 'Wrong code. Type the newest 6 digits.';
    onRightCode?.call();
    return null;
  }

  @override
  String? get memberId => _in ? member : null;
  String member = 'amy';

  /// Can't be reached for it.
  bool offline = false;
  int everywhere = 0;

  @override
  Future<void> signOutEverywhere() async {
    if (offline) throw Exception('offline');
    everywhere++;
    await signOut();
  }

  @override
  Future<void> signOut() async {
    _in = false;
    _ctrl.add(false);
  }
}

/// One screen on its own.
Widget wrap(PointsApi api, Widget child, {ClubApi? club, CompaniesApi? companies, RewardsApi? rewards, IntroductionsApi? introductions, Key? key}) => AppScope(
    key: key,
    api: api,
    club: club,
    companies: companies,
    rewards: rewards,
    introductions: introductions,
    child: MaterialApp(theme: buildTheme(), home: child));

/// The whole app, signed in unless [auth] says otherwise, with a stand-in for the camera.
Widget app(PointsApi api,
        {ClubApi? club, CompaniesApi? companies, RewardsApi? rewards, IntroductionsApi? introductions, AuthGate? auth, ChatHub? chat, ScannerBuilder? scanner}) =>
    AnchorClubApp(
      api: api,
      club: club ?? FakeClubApi(),
      companies: companies ?? FakeCompaniesApi(),
      rewards: rewards ?? FakeRewardsApi(),
      introductions: introductions ?? FakeIntroductionsApi(),
      auth: auth ?? FakeAuth(signedIn: true),
      chat: chat,
      scanner: scanner ?? (_) => const FakeCamera(),
    );

class FakeCamera extends StatelessWidget {
  const FakeCamera({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// Opens the app at the size of a usual phone, unless the test chose a size itself.
Future<void> start(WidgetTester tester, PointsApi api,
    {ClubApi? club, CompaniesApi? companies, RewardsApi? rewards, IntroductionsApi? introductions, AuthGate? auth, ChatHub? chat, ScannerBuilder? scanner}) async {
  if (tester.view.devicePixelRatio != 1) {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(app(api, club: club, companies: companies, rewards: rewards, introductions: introductions, auth: auth, chat: chat, scanner: scanner));
  await tester.pumpAndSettle();
}

/// Scrolls to it when needed, then taps it.
Future<void> tapKey(WidgetTester tester, String key) async {
  // The bar doesn't listen for a moment after it changed.
  if (key.startsWith('bar-')) await tester.pump(const Duration(milliseconds: 300));
  final target = find.byKey(Key(key));
  if (target.evaluate().isEmpty) await tester.scrollUntilVisible(target, 200, scrollable: find.byType(Scrollable).first);
  if (target.hitTestable().evaluate().isEmpty) await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target, warnIfMissed: false);
  await tester.pumpAndSettle();
}

/// The phone's back button.
Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

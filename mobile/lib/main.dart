import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/app_scope.dart';
import 'src/chat/chat_api.dart';
import 'src/chat/chat_hub.dart';
import 'src/chat/phone_alerts.dart';
import 'src/club_api.dart';
import 'src/companies_api.dart';
import 'src/introductions_api.dart';
import 'src/login_store.dart';
import 'src/points_api.dart';
import 'src/rewards_api.dart';
import 'src/screens/login_screen.dart';
import 'src/screens/scan_screen.dart';
import 'src/screens/shell_screen.dart';
import 'src/server_message.dart';
import 'src/theme.dart';

// Given at build time, for example:
// flutter run --dart-define=SUPABASE_URL=https://xxxx.supabase.co --dart-define=SUPABASE_KEY=...
// The publishable (anon) key is public by design; every rule is enforced in the database.
const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_url.isEmpty || _key.isEmpty) {
    runApp(const _MissingConfig());
    return;
  }
  await Supabase.initialize(
    url: _url,
    publishableKey: _key,
    authOptions: FlutterAuthClientOptions(localStorage: LoginStore(_url)),
    // Without a limit a stalled connection never answers, and Confirm can't be left while it waits.
    // Running out of time counts as "network": the points may have moved, so the request key is kept.
    postgrestOptions: const PostgrestClientOptions(requestTimeout: Duration(seconds: 30)),
  );
  final client = Supabase.instance.client;
  final auth = SupabaseAuthGate(client,
      // A login of its own that is never stored, only to check a password.
      checker: () => SupabaseClient(_url, _key, authOptions: const AuthClientOptions(autoRefreshToken: false)));
  runApp(AnchorClubApp(
      api: SupabasePointsApi(client),
      club: SupabaseClubApi(client),
      companies: SupabaseCompaniesApi(client),
      rewards: SupabaseRewardsApi(client),
      introductions: SupabaseIntroductionsApi(client),
      chat: ChatHub(SupabaseChatApi(client), member: () => auth.memberId, phoneAlerts: FirebaseAlerts()),
      auth: auth));
}

/// Login state, kept behind a small interface so tests can fake it.
abstract class AuthGate {
  bool get signedIn;
  Stream<bool> get changes;
  Future<String?> signIn(String email, String password);
  Future<void> signOut();

  /// Ends the member's other logins, then this one. Throws when the server can't be reached: then nothing has ended.
  Future<void> signOutEverywhere();

  /// The account's id, or null when nobody is logged in.
  String? get memberId;

  /// Replaces the temporary password an admin gave. Returns what went wrong, or null.
  Future<String?> changePassword(String current, String next);

  /// Two-step login: the 6 digits of any phone they set up. Returns what went wrong, or null.
  Future<String?> verifyCode(String code);
}

class SupabaseAuthGate implements AuthGate {
  SupabaseAuthGate(this.client, {this.checker});
  final SupabaseClient client;
  final SupabaseClient Function()? checker;

  @override
  bool get signedIn => client.auth.currentSession != null;

  @override
  Stream<bool> get changes => client.auth.onAuthStateChange.map((e) => e.session != null);

  @override
  Future<String?> signIn(String email, String password) async {
    try {
      await client.auth.signInWithPassword(email: email, password: password);
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'Couldn\'t reach AnchorClub. Check your connection and try again.';
    }
  }

  @override
  Future<void> signOut() => client.auth.signOut();

  @override
  Future<void> signOutEverywhere() async {
    // The others first: the other way round a lost connection would end this login and leave the lost phone's open.
    await client.auth.signOut(scope: SignOutScope.others);
    await signOut();
  }

  @override
  String? get memberId => client.auth.currentUser?.id;

  @override
  Future<String?> changePassword(String current, String next) async {
    final email = client.auth.currentUser?.email;
    if (email == null) return 'Please log in again.';
    try {
      // Checked first, so a phone left logged in can't be used to take the account over.
      if (await _refused(email, current)) {
        // The new password may be saved already, when an earlier try lost its connection before the last step.
        if (await _refused(email, next)) return 'The temporary password is wrong.';
      } else {
        await client.auth.updateUser(UserAttributes(password: next));
      }
      // Tells the database that the member has chosen their own; it checks that this is true.
      await client.rpc('finish_password_change');
      return null;
    } on AuthException catch (e) {
      return e.code == 'same_password' ? 'Choose a password that is different from the temporary one.' : e.message;
    } on PostgrestException catch (e) {
      return serverMessage(e.code);
    } catch (_) {
      return noConnection;
    }
  }

  /// With two-step login the check uses a login of its own: logging in again here would lose the code that was typed, and a
  /// password can only be changed by a login that has it.
  Future<bool> _refused(String email, String password) async {
    final second = client.auth.mfa.getAuthenticatorAssuranceLevel().nextLevel == AuthenticatorAssuranceLevels.aal2;
    final other = second ? checker?.call() : null;
    try {
      await (other ?? client).auth.signInWithPassword(email: email, password: password);
      await other?.auth.signOut(scope: SignOutScope.local);
      return false;
    } on AuthException catch (e) {
      if (e.code == 'invalid_credentials') return true;
      rethrow;
    } finally {
      await other?.dispose();
    }
  }

  @override
  Future<String?> verifyCode(String code) async {
    try {
      final phones = (await client.auth.mfa.listFactors()).totp.where((f) => f.status == FactorStatus.verified);
      if (phones.isEmpty) return 'No phone is set up for this account. Log in again.';
      AuthException? wrong;
      for (final f in phones) {
        try {
          await client.auth.mfa.challengeAndVerify(factorId: f.id, code: code);
          return null;
        } on AuthException catch (e) {
          wrong = e;
          if (e.code != 'mfa_verification_failed') break;
        }
      }
      return wrong?.code == 'mfa_verification_failed' ? 'Wrong code. Type the newest 6 digits.' : wrong?.message;
    } on AuthRetryableFetchException {
      return noConnection;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return noConnection;
    }
  }
}

class AnchorClubApp extends StatefulWidget {
  const AnchorClubApp(
      {super.key, required this.api, required this.club, required this.companies, required this.rewards, required this.introductions, required this.auth, this.chat, this.scanner});

  final PointsApi api;
  final ClubApi club;
  final CompaniesApi companies;
  final RewardsApi rewards;
  final IntroductionsApi introductions;
  final AuthGate auth;

  /// Null: this app has no chat.
  final ChatHub? chat;

  /// Tests pass their own stand-in for the camera.
  final ScannerBuilder? scanner;

  @override
  State<AnchorClubApp> createState() => _AnchorClubAppState();
}

class _AnchorClubAppState extends State<AnchorClubApp> {
  late bool _signedIn = widget.auth.signedIn;
  StreamSubscription<bool>? _sub;
  final _routes = RouteObserver<PageRoute<dynamic>>();
  final _balanceHidden = ValueNotifier(false);

  /// The password just typed at login, so a member with a temporary one isn't asked for it twice.
  /// The shell takes it as soon as it knows, and it is never kept anywhere else.
  String? _typed;

  Future<String?> _signIn(String email, String password) async {
    _typed = password; // before the answer: the shell can open before signIn returns
    final problem = await widget.auth.signIn(email, password);
    if (problem != null) _typed = null;
    return problem;
  }

  String? _takeTyped() {
    final typed = _typed;
    _typed = null;
    return typed;
  }

  @override
  void initState() {
    super.initState();
    _sub = widget.auth.changes.listen((v) {
      if (!mounted || v == _signedIn) return;
      _balanceHidden.value = false; // the next person starts with their own choice
      // Signed out while a screen was open above (the login ran out): close it, it shows their points.
      if (!v) {
        _routes.navigator?.popUntil((r) => r.isFirst);
        widget.chat?.stop();
      }
      setState(() => _signedIn = v);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _balanceHidden.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      api: widget.api,
      club: widget.club,
      companies: widget.companies,
      rewards: widget.rewards,
      introductions: widget.introductions,
      chat: widget.chat,
      balanceHidden: _balanceHidden,
      child: MaterialApp(
        title: 'AnchorClub',
        theme: buildTheme(),
        navigatorObservers: [_routes],
        home: _signedIn
            ? ShellScreen(
                signOut: widget.auth.signOut,
                signOutEverywhere: widget.auth.signOutEverywhere,
                changePassword: widget.auth.changePassword,
                verifyCode: widget.auth.verifyCode,
                takeTypedPassword: _takeTyped,
                routes: _routes,
                scanner: widget.scanner)
            : LoginScreen(signIn: _signIn),
      ),
    );
  }
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();

  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('This build has no server address. Build it with SUPABASE_URL and SUPABASE_KEY.'),
            ),
          ),
        ),
      );
}

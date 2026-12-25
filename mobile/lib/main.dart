import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/app_scope.dart';
import 'src/club_api.dart';
import 'src/points_api.dart';
import 'src/screens/login_screen.dart';
import 'src/screens/scan_screen.dart';
import 'src/screens/shell_screen.dart';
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
    // Without a limit a stalled connection never answers, and Confirm can't be left while it waits.
    // Running out of time counts as "network": the points may have moved, so the request key is kept.
    postgrestOptions: const PostgrestClientOptions(requestTimeout: Duration(seconds: 30)),
  );
  final client = Supabase.instance.client;
  runApp(AnchorClubApp(api: SupabasePointsApi(client), club: SupabaseClubApi(client), auth: SupabaseAuthGate(client)));
}

/// Login state, kept behind a small interface so tests can fake it.
abstract class AuthGate {
  bool get signedIn;
  Stream<bool> get changes;
  Future<String?> signIn(String email, String password);
  Future<void> signOut();
}

class SupabaseAuthGate implements AuthGate {
  SupabaseAuthGate(this.client);
  final SupabaseClient client;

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
}

class AnchorClubApp extends StatefulWidget {
  const AnchorClubApp({super.key, required this.api, required this.club, required this.auth, this.scanner});

  final PointsApi api;
  final ClubApi club;
  final AuthGate auth;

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

  @override
  void initState() {
    super.initState();
    _sub = widget.auth.changes.listen((v) {
      if (!mounted || v == _signedIn) return;
      _balanceHidden.value = false; // the next person starts with their own choice
      // Signed out while a screen was open above (the login ran out): close it, it shows their points.
      if (!v) _routes.navigator?.popUntil((r) => r.isFirst);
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
      balanceHidden: _balanceHidden,
      child: MaterialApp(
        title: 'AnchorClub',
        theme: buildTheme(),
        navigatorObservers: [_routes],
        home: _signedIn
            ? ShellScreen(signOut: widget.auth.signOut, routes: _routes, scanner: widget.scanner)
            : LoginScreen(signIn: widget.auth.signIn),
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

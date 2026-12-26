import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_version.dart';
import '../widgets.dart';
import 'update_screen.dart';

/// Email and password login. [signIn] returns an error message or null.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.signIn});

  final Future<String?> Function(String email, String password) signIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _show = false;
  String? _error;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.signIn(_email.text.trim(), _password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 24),
            children: [
              const Center(child: AppLogo(size: 96)),
              const SizedBox(height: 14),
              const Text('AnchorClub', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              const SizedBox(height: 24),
              SoftCard(padding: const EdgeInsets.all(20), child: _form(context)),
              TextButton(
                  key: const Key('privacy'), onPressed: () => openSite(context, const AppNews().page('privacy')), child: const Text('Privacy notice')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _form(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Log in with the same email and password as the AnchorClub website.'),
        const SizedBox(height: 18),
        TextField(
          key: const Key('email'),
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('password'),
          controller: _password,
          obscureText: !_show,
          autofillHints: const [AutofillHints.password],
          decoration: InputDecoration(
            labelText: 'Password',
            suffixIcon: IconButton(
              tooltip: _show ? 'Hide password' : 'Show password',
              icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _show = !_show),
            ),
          ),
          onSubmitted: (_) => _go(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 20),
        FilledButton(onPressed: _busy ? null : _go, child: const Text('Log in')),
      ]);
}

import 'package:material_ui/material_ui.dart';

import '../widgets.dart';

/// Shown instead of the whole app after an admin reset the member's password, until they choose their own.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key, this.temporary, required this.change, required this.onDone, required this.signOut});

  /// The temporary password, when it was typed at login a moment ago. Otherwise the member types it here, so
  /// a phone that was left logged in can't be used to set a new password.
  final String? temporary;

  /// Returns what went wrong, or null.
  final Future<String?> Function(String current, String next) change;
  final VoidCallback onDone;
  final Future<void> Function() signOut;

  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

/// The same rules and words as validatePasswordChange() on the website.
String? newPasswordProblem(String current, String next, String again) {
  if (current.isEmpty) return 'Please enter the temporary password.';
  if (next.length < 8) return 'The new password needs at least 8 characters.';
  if (next == current) return 'Choose a password that is different from the temporary one.';
  if (next != again) return 'The two new passwords do not match.';
  return null;
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  late final _current = TextEditingController(text: widget.temporary ?? '');
  late final _askCurrent = widget.temporary == null;
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = newPasswordProblem(_current.text, _next.text, _again.text);
    setState(() {
      _error = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    final refused = await widget.change(_current.text, _next.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = refused;
    });
    if (refused == null) widget.onDone();
  }

  Widget _field(String key, String label, TextEditingController text, {ValueChanged<String>? onSubmitted}) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: TextField(
          key: Key(key),
          controller: text,
          obscureText: !_show,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(labelText: label),
          onSubmitted: onSubmitted,
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 24),
            children: [
              const Center(child: AppLogo(size: 72)),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                child: const Text('Set a new password',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 20),
              SoftCard(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('The club gave you a temporary password. Choose your own to continue.'),
                  if (_askCurrent) _field('temporary', 'Temporary password', _current),
                  _field('new-password', 'New password, at least 8 characters', _next),
                  _field('again', 'New password again', _again, onSubmitted: (_) => _busy ? null : _save()),
                  CheckboxListTile(
                    key: const Key('show-passwords'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Show passwords'),
                    value: _show,
                    onChanged: (v) => setState(() => _show = v == true),
                  ),
                  if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  const SizedBox(height: 14),
                  FilledButton(
                      key: const Key('save-password'), onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save and continue')),
                ]),
              ),
              TextButton(onPressed: widget.signOut, child: const Text('Log out')),
            ],
          ),
        ),
      );
}

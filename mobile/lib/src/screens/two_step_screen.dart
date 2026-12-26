import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../club_api.dart';
import '../two_step.dart';
import '../widgets.dart';

/// Shown to staff after their password: the 6 digits of their authenticator app, or a recovery code when the phone is lost.
class TwoStepScreen extends StatefulWidget {
  const TwoStepScreen({super.key, required this.verify, required this.recover, required this.onDone, required this.onRecovered, this.onLater, required this.signOut});

  /// Returns what went wrong, or null.
  final Future<String?> Function(String code) verify;

  /// Throws a [ClubError] when the code isn't accepted.
  final Future<void> Function(String code) recover;
  final VoidCallback onDone;
  final VoidCallback onRecovered;

  /// Goes on with what a member has. Null when that isn't possible yet.
  final VoidCallback? onLater;
  final Future<void> Function() signOut;

  @override
  State<TwoStepScreen> createState() => _TwoStepScreenState();
}

class _TwoStepScreenState extends State<TwoStepScreen> {
  final _text = TextEditingController();
  bool _lost = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _switch() => setState(() {
        _lost = !_lost;
        _error = null;
        _text.clear();
      });

  Future<void> _go() async {
    final code = _lost ? cleanRecoveryCode(_text.text) : cleanCode(_text.text);
    setState(() {
      _error = code != null ? null : (_lost ? 'A recovery code looks like ABCD-2345.' : 'Type the 6 digits from the app.');
      _busy = code != null;
    });
    if (code == null) return;
    String? refused;
    if (_lost) {
      try {
        await widget.recover(code);
      } on ClubError catch (e) {
        refused = e.message;
      }
    } else {
      refused = await widget.verify(code);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = refused;
      _text.clear();
    });
    if (refused == null) _lost ? widget.onRecovered() : widget.onDone();
  }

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
                child: Text(_lost ? 'Use a recovery code' : 'Your code, please',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 20),
              SoftCard(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(_lost
                      ? 'Type one of the codes you kept. It removes your old phone from two-step login and ends your other logins.'
                      : 'Open your authenticator app and type the 6 digits for AnchorClub.'),
                  const SizedBox(height: 14),
                  TextField(
                    key: const Key('two-step-code'),
                    controller: _text,
                    keyboardType: _lost ? TextInputType.visiblePassword : TextInputType.number,
                    textCapitalization: _lost ? TextCapitalization.characters : TextCapitalization.none,
                    autofillHints: _lost ? null : const [AutofillHints.oneTimeCode],
                    inputFormatters: [LengthLimitingTextInputFormatter(12)],
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: _lost ? 'Recovery code' : 'The 6 digits'),
                    onSubmitted: (_) => _busy ? null : _go(),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  const SizedBox(height: 14),
                  FilledButton(key: const Key('two-step-go'), onPressed: _busy ? null : _go, child: Text(_busy ? 'Checking…' : 'Continue')),
                  TextButton(
                      key: const Key('two-step-lost'),
                      onPressed: _busy ? null : _switch,
                      child: Text(_lost ? 'Back to the 6 digits' : 'I don\'t have my phone')),
                ]),
              ),
              if (widget.onLater != null)
                TextButton(key: const Key('two-step-later'), onPressed: widget.onLater, child: const Text('Not now, continue as a member')),
              TextButton(onPressed: widget.signOut, child: const Text('Log out')),
            ],
          ),
        ),
      );
}

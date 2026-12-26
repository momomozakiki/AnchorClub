import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'app_scope.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// Shows a one-time QR code with its countdown. Checks every few seconds
/// whether the other member has used it, and lets the owner cancel it.
class CodeView extends StatefulWidget {
  const CodeView({
    super.key,
    required this.codeId,
    required this.qr,
    required this.expiresAt,
    required this.headline,
    required this.explain,
    this.onUsed,
    this.pollEvery = const Duration(seconds: 3),
  });

  final String codeId;
  final String qr;
  final DateTime expiresAt;
  final String headline;
  final String explain;

  /// Called once when the code was used, for screens that show their own answer.
  final VoidCallback? onUsed;
  final Duration pollEvery;

  @override
  State<CodeView> createState() => _CodeViewState();
}

class _CodeViewState extends State<CodeView> {
  Timer? _tick;
  Timer? _poll;
  String _status = 'open';

  /// Past its time on this phone's clock, which may be wrong. Only the server says it has expired.
  bool _timeUp = false;

  /// The last check after that got no answer.
  bool _unknown = false;

  /// Slower once the time is up, when each check is two calls.
  static const _lateEvery = Duration(seconds: 10);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (_status == 'open' && !widget.expiresAt.isAfter(DateTime.now())) _onTimeUp();
    });
    _poll = Timer.periodic(widget.pollEvery, (_) => _check());
  }

  void _onTimeUp() {
    _tick?.cancel();
    _poll?.cancel();
    _poll = Timer.periodic(_lateEvery, (_) => _check());
    setState(() => _timeUp = true);
    _check();
  }

  Future<void> _check() async {
    if (_status != 'open') return;
    final api = AppScope.apiOf(context);
    // The server marks a code expired, and gives its points back, when its owner asks for their balance.
    // Without this the code would say "open" for ever.
    if (_timeUp) await api.my();
    final s = await api.codeStatus(widget.codeId);
    if (!mounted || _status != 'open') return;
    if (s == null || s == 'open') {
      setState(() => _unknown = _timeUp && s == null);
    } else {
      _finish(s);
    }
  }

  void _finish(String status) {
    _tick?.cancel();
    _poll?.cancel();
    setState(() => _status = status);
    if (status == 'used') widget.onUsed?.call();
  }

  Future<void> _cancel() async {
    setState(() => _busy = true);
    final r = await AppScope.apiOf(context).cancel(widget.codeId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) {
      _finish('cancelled');
    } else {
      showMessage(context, r.message);
      _check();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.expiresAt.difference(DateTime.now());
    if (_status != 'open') {
      final (icon, text) = switch (_status) {
        'used' => (Icons.check, 'Done. The other member has used this code.'),
        'cancelled' => (Icons.close, 'Cancelled. Nothing was moved by this code.'),
        _ => (Icons.timer_off, 'This code has expired. Nothing was moved by it.'),
      };
      return ResultView(
        icon: icon,
        button: 'Back',
        onButton: () => Navigator.of(context).pop(true),
        children: [Text(text, key: const Key('code-result'), textAlign: TextAlign.center)],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SoftCard(
          child: Column(children: [
            Text(widget.headline,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, fontFeatures: tabular),
                textAlign: TextAlign.center),
            Padding(
              padding: const EdgeInsets.all(12),
              child: QrImageView(
                  data: widget.qr, size: 240, backgroundColor: Colors.white, semanticsLabel: 'One-time QR code'),
            ),
            Text(
                _unknown
                    ? 'Couldn\'t check this code. Look at History before making a new one.'
                    : _timeUp
                        ? 'The time is up. Checking with the club...'
                        : 'Expires in ${formatCountdown(left)}',
                textAlign: TextAlign.center,
                key: const Key('countdown'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: tabular)),
            const SizedBox(height: 8),
            Text(widget.explain, textAlign: TextAlign.center),
          ]),
        ),
        OutlinedButton(onPressed: _busy ? null : _cancel, child: const Text('Cancel code')),
      ],
    );
  }
}

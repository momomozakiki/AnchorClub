import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'app_scope.dart';
import 'format.dart';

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
    this.pollEvery = const Duration(seconds: 3),
  });

  final String codeId;
  final String qr;
  final DateTime expiresAt;
  final String headline;
  final String explain;
  final Duration pollEvery;

  @override
  State<CodeView> createState() => _CodeViewState();
}

class _CodeViewState extends State<CodeView> {
  Timer? _tick;
  Timer? _poll;
  String _status = 'open';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (_status == 'open' && !widget.expiresAt.isAfter(DateTime.now())) {
        _finish('expired');
      }
    });
    _poll = Timer.periodic(widget.pollEvery, (_) => _check());
  }

  Future<void> _check() async {
    if (_status != 'open') return;
    final s = await AppScope.apiOf(context).codeStatus(widget.codeId);
    if (!mounted || s == null || s == 'open') return;
    _finish(s);
  }

  void _finish(String status) {
    _tick?.cancel();
    _poll?.cancel();
    setState(() => _status = status);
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
        'used' => (Icons.check_circle, 'Done. The other member has used this code.'),
        'cancelled' => (Icons.cancel, 'Cancelled. Nothing was moved by this code.'),
        _ => (Icons.timer_off, 'This code has expired. Nothing was moved by it.'),
      };
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 64),
          const SizedBox(height: 12),
          Text(text, key: const Key('code-result'), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Back')),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.headline, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(12),
          child: QrImageView(data: widget.qr, size: 240, backgroundColor: Colors.white),
        ),
        const SizedBox(height: 8),
        Text('Expires in ${formatCountdown(left)}', key: const Key('countdown')),
        const SizedBox(height: 8),
        Text(widget.explain, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: _busy ? null : _cancel, child: const Text('Cancel code')),
      ],
    );
  }
}

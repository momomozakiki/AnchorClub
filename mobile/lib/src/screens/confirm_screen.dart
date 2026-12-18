import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';

/// Shows what a scanned code will do, from the server, before anything moves.
class ConfirmScreen extends StatefulWidget {
  const ConfirmScreen({super.key, required this.code});

  final String code;

  @override
  State<ConfirmScreen> createState() => _ConfirmScreenState();
}

class _ConfirmScreenState extends State<ConfirmScreen> {
  final _pin = TextEditingController();
  final _key = RequestKey();
  PointsResult? _preview;
  PointsResult? _done;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_preview == null) _load();
  }

  Future<void> _load() async {
    final r = await AppScope.apiOf(context).preview(widget.code);
    if (mounted) setState(() => _preview = r);
  }

  Future<void> _confirm() async {
    final p = _preview!;
    final api = AppScope.apiOf(context);
    final pay = p['action'] == 'pay';
    if (pay && !RegExp(r'^\d{6}$').hasMatch(_pin.text)) {
      showMessage(context, 'Enter your 6-digit points PIN.');
      return;
    }
    setState(() => _busy = true);
    final r = pay ? await api.pay(widget.code, _pin.text, _key.value) : await api.claim(widget.code, _key.value);
    _key.after(r.ok ? null : r.error);
    _pin.clear();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) _done = r;
    });
    if (!r.ok) showMessage(context, r.message);
  }

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    return Scaffold(
      appBar: AppBar(title: const Text('Confirm')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: p == null
            ? const Center(child: CircularProgressIndicator())
            : !p.ok
                ? _message(p.message, ok: false)
                : _done != null
                    ? _message(
                        p['action'] == 'pay'
                            ? 'Paid ${formatPoints(p['amount'] as num)} points to ${p['other']}.'
                            : 'Collected ${formatPoints(p['amount'] as num)} points from ${p['other']}.',
                        ok: true,
                        balance: _done!['balance'] as num?,
                      )
                    : _ask(p),
      ),
    );
  }

  Widget _message(String text, {required bool ok, num? balance}) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(ok ? Icons.check_circle : Icons.error_outline, size: 64),
          const SizedBox(height: 12),
          Text(text, key: const Key('confirm-result'), textAlign: TextAlign.center),
          if (balance != null) Text('Balance now: ${formatPoints(balance)} points', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Done')),
        ],
      );

  Widget _ask(PointsResult p) {
    final pay = p['action'] == 'pay';
    final amount = formatPoints(p['amount'] as num);
    final note = p['note'] as String?;
    return ListView(
      children: [
        Text(
          pay ? 'Pay $amount points' : 'Collect $amount points',
          key: const Key('confirm-title'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(pay ? 'To ${p['other']}' : 'From ${p['other']}'),
        if (note != null && note.isNotEmpty) Text('Note: $note'),
        const SizedBox(height: 8),
        Text(pay
            ? 'Check the name and amount. Points sent to the wrong member can\'t be taken back.'
            : 'The points go into your balance straight away.'),
        if (pay) PinField(key: const Key('pin'), controller: _pin),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('confirm'),
          onPressed: _busy ? null : _confirm,
          child: Text(pay ? 'Pay $amount points' : 'Collect $amount points'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      ],
    );
  }
}

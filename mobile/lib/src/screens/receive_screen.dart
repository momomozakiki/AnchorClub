import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../code_view.dart';
import '../format.dart';

/// "Receive": the member asks for an amount; the payer scans and confirms
/// with their own PIN.
class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _key = RequestKey();
  bool _busy = false;
  ({String id, String qr, DateTime expires, int amount})? _code;

  Future<void> _make() async {
    final amount = parsePoints(_amount.text);
    if (amount == null || amount < 1) {
      showMessage(context, 'Enter the number of points to receive.');
      return;
    }
    setState(() => _busy = true);
    final api = AppScope.apiOf(context);
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final r = await api.createRequest(amount, note, _key.value);
    _key.after(r.ok ? null : r.error);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      showMessage(context, r.message);
      return;
    }
    final qr = r['qr'] as String?;
    if (qr == null) {
      // The server made it on an earlier try but shows a code only once.
      await api.cancel(r['code_id'] as String);
      if (mounted) showMessage(context, 'The connection dropped. Please make the code again.');
      return;
    }
    setState(() => _code = (
          id: r['code_id'] as String,
          qr: qr,
          expires: DateTime.parse(r['expires_at'] as String).toLocal(),
          amount: amount,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return Scaffold(
      appBar: AppBar(title: const Text('Receive points')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: code != null
            ? CodeView(
                codeId: code.id,
                qr: code.qr,
                expiresAt: code.expires,
                headline: 'Receive ${formatPoints(code.amount)} points',
                explain: 'Ask the other member to scan this and confirm with their PIN. '
                    'It works once.',
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('amount'),
                    controller: _amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Points to receive'),
                  ),
                  TextField(
                    key: const Key('note'),
                    controller: _note,
                    maxLength: 50,
                    decoration: const InputDecoration(labelText: 'Note (optional)'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('make'),
                    onPressed: _busy ? null : _make,
                    child: const Text('Show my code'),
                  ),
                ],
              ),
      ),
    );
  }
}

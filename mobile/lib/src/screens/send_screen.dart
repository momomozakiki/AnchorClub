import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../code_view.dart';
import '../format.dart';
import '../points_api.dart';

/// "Send": the points leave the balance now and wait in a one-time code.
/// Whoever scans it first collects them, unless it is locked to one member.
class SendScreen extends StatefulWidget {
  const SendScreen({super.key, required this.me});

  final PointsResult me;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _forId = TextEditingController();
  final _pin = TextEditingController();
  final _key = RequestKey();
  bool _busy = false;
  ({String id, String qr, DateTime expires, int amount, bool locked})? _code;

  Future<void> _make() async {
    final amount = parsePoints(_amount.text);
    if (amount == null || amount < 1) {
      showMessage(context, 'Enter the number of points to send.');
      return;
    }
    int? forNo;
    if (_forId.text.trim().isNotEmpty) {
      forNo = int.tryParse(_forId.text.trim());
      if (forNo == null || forNo < 1 || forNo > 99999999) {
        showMessage(context, 'The Earth Card ID No. is up to 8 digits.');
        return;
      }
    }
    setState(() => _busy = true);
    final api = AppScope.apiOf(context);
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final r = await api.createGift(amount, note, forNo, _pin.text, _key.value);
    _key.after(r.ok ? null : r.error);
    _pin.clear();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      showMessage(context, r.message);
      return;
    }
    final qr = r['qr'] as String?;
    if (qr == null) {
      await api.cancel(r['code_id'] as String);
      if (mounted) {
        showMessage(context, 'The connection dropped. The points are back in your balance; please try again.');
      }
      return;
    }
    setState(() => _code = (
          id: r['code_id'] as String,
          qr: qr,
          expires: DateTime.parse(r['expires_at'] as String).toLocal(),
          amount: amount,
          locked: forNo != null,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    final me = widget.me;
    return Scaffold(
      appBar: AppBar(title: const Text('Send points')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: code != null
            ? CodeView(
                codeId: code.id,
                qr: code.qr,
                expiresAt: code.expires,
                headline: 'Send ${formatPoints(code.amount)} points',
                explain: code.locked
                    ? 'Only the member you chose can collect this. Unused points come back to you when it expires.'
                    : 'Anyone who scans this first collects the points, so show it only to the right person. '
                        'Unused points come back to you when it expires.',
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Balance: ${formatPoints(me['balance'] as num)} points. '
                      'Up to ${formatPoints(me['max_per_transfer'] as num)} per code.'),
                  TextField(
                    key: const Key('amount'),
                    controller: _amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Points to send'),
                  ),
                  TextField(
                    key: const Key('note'),
                    controller: _note,
                    maxLength: 50,
                    decoration: const InputDecoration(labelText: 'Note (optional)'),
                  ),
                  TextField(
                    key: const Key('for-id'),
                    controller: _forId,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    decoration: const InputDecoration(
                      labelText: 'Only for Earth Card ID No. (optional, safer)',
                      counterText: '',
                    ),
                  ),
                  PinField(key: const Key('pin'), controller: _pin),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('make'),
                    onPressed: _busy ? null : _make,
                    child: const Text('Make Send code'),
                  ),
                ],
              ),
      ),
    );
  }
}

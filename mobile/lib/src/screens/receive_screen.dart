import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../code_view.dart';
import '../format.dart';
import '../make_code.dart';

/// "Receive": the member asks for an amount; the payer scans and confirms
/// with their own PIN. An admin scanning it can also top it up from stock.
///
/// With [stock], an admin asks the Super Admin for top-up stock instead.
class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key, this.stock = false});

  final bool stock;

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _key = RequestKey();
  bool _busy = false;
  MadeCode? _code;

  Future<void> _make() async {
    final amount = parsePoints(_amount.text);
    if (amount == null || amount < 1) {
      showMessage(context, 'Enter the number of points to receive.');
      return;
    }
    setState(() => _busy = true);
    final api = AppScope.apiOf(context);
    final r = await makeCode(
      api: api,
      key: _key,
      amount: amount,
      noteText: _note.text,
      create: widget.stock ? api.createStockRequest : api.createRequest,
      stillHere: () => mounted,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _code = r.code;
    });
    if (r.problem != null) showMessage(context, r.problem!);
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return Scaffold(
      appBar: AppBar(title: Text(widget.stock ? 'Ask for top-up stock' : 'Receive points')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: code != null
            ? CodeView(
                codeId: code.id,
                qr: code.qr,
                expiresAt: code.expires,
                headline: widget.stock
                    ? 'Top-up stock: ${formatPoints(code.amount)} points'
                    : 'Receive ${formatPoints(code.amount)} points',
                explain: widget.stock
                    ? 'Ask the Super Admin to scan this and confirm with their PIN. It works once.'
                    : 'Ask the other member to scan this and confirm with their PIN. '
                        'It works once.',
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('amount'),
                    controller: _amount,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: widget.stock ? 'Top-up stock to ask for' : 'Points to receive'),
                  ),
                  const SizedBox(height: 14),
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

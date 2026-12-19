import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';

/// Shows what a scanned code will do, from the server, before anything moves.
///
/// Admins scanning a member's Receive code can top it up from their top-up
/// stock (the Super Admin creates the points) instead of paying from their own
/// points. A stock code from an admin can only be given by the Super Admin.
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

  /// For an admin on a Receive code: top up (true) or pay from my own points (false).
  bool _topUp = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_preview == null) _load();
  }

  Future<void> _load() async {
    final r = await AppScope.apiOf(context).preview(widget.code);
    if (mounted) setState(() => _preview = r);
  }

  /// 'pay', 'collect', 'top_up' or 'give_stock'.
  String _mode(PointsResult p) {
    final action = p['action'] as String?;
    if (action == 'give_stock') return 'give_stock';
    if (action == 'pay' && p['can_top_up'] == true && _topUp) return 'top_up';
    return action ?? 'pay';
  }

  Future<void> _confirm() async {
    final p = _preview!;
    final api = AppScope.apiOf(context);
    final mode = _mode(p);
    final needsPin = mode != 'collect';
    if (needsPin && !RegExp(r'^\d{6}$').hasMatch(_pin.text)) {
      showMessage(context, 'Enter your 6-digit points PIN.');
      return;
    }
    setState(() => _busy = true);
    final PointsResult r;
    switch (mode) {
      case 'collect':
        r = await api.claim(widget.code, _key.value);
      case 'top_up':
      case 'give_stock':
        r = await api.topupPay(widget.code, _pin.text, _key.value);
      default:
        r = await api.pay(widget.code, _pin.text, _key.value);
    }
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
                    ? _doneMessage(p, _done!)
                    : _ask(p),
      ),
    );
  }

  Widget _doneMessage(PointsResult p, PointsResult done) {
    final amount = formatPoints(p['amount'] as num);
    switch (_mode(p)) {
      case 'collect':
        return _message('Collected $amount points from ${p['other']}.', ok: true, balance: done['balance'] as num?);
      case 'give_stock':
        return _message('Gave $amount points of top-up stock to ${p['other']}.', ok: true);
      case 'top_up':
        final stock = done['stock'] as num?;
        return _message(
          'Topped up $amount points to ${p['other']}.',
          ok: true,
          extra: done['created'] == true || stock == null ? null : 'Your top-up stock now: ${formatPoints(stock)} points',
        );
      default:
        return _message('Paid $amount points to ${p['other']}.', ok: true, balance: done['balance'] as num?);
    }
  }

  Widget _message(String text, {required bool ok, num? balance, String? extra}) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(ok ? Icons.check_circle : Icons.error_outline, size: 64),
          const SizedBox(height: 12),
          Text(text, key: const Key('confirm-result'), textAlign: TextAlign.center),
          if (balance != null) Text('Balance now: ${formatPoints(balance)} points', textAlign: TextAlign.center),
          if (extra != null) Text(extra, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Done')),
        ],
      );

  Widget _ask(PointsResult p) {
    final mode = _mode(p);
    final amount = formatPoints(p['amount'] as num);
    final note = p['note'] as String?;
    final superAdmin = p['is_super_admin'] == true;
    final stock = p['stock'] as num?;
    final action = switch (mode) {
      'collect' => 'Collect $amount points',
      'top_up' => 'Top up $amount points',
      'give_stock' => 'Give $amount points of top-up stock',
      _ => 'Pay $amount points',
    };
    final explain = switch (mode) {
      'collect' => 'The points go into your balance straight away.',
      'top_up' => superAdmin
          ? 'As Super Admin you create these points. Check the name and amount first.'
          : 'The points come from your top-up stock (${formatPoints(stock ?? 0)} points). Check the name and amount first.',
      'give_stock' => 'You create these points as the admin\'s top-up stock. They can only use it to top up members.',
      _ => 'Check the name and amount. Points sent to the wrong member can\'t be taken back.',
    };
    return ListView(
      children: [
        Text(action, key: const Key('confirm-title'), style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(mode == 'collect' ? 'From ${p['other']}' : 'To ${p['other']}'),
        if (note != null && note.isNotEmpty) Text('Note: $note'),
        if (p['action'] == 'pay' && p['can_top_up'] == true) ...[
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            key: const Key('topup-or-pay'),
            segments: [
              ButtonSegment(value: true, label: Text(superAdmin ? 'Top up' : 'Top up from stock')),
              const ButtonSegment(value: false, label: Text('Pay from my points')),
            ],
            selected: {_topUp},
            onSelectionChanged: (v) => setState(() => _topUp = v.first),
          ),
        ],
        const SizedBox(height: 8),
        Text(explain),
        if (mode != 'collect') PinField(key: const Key('pin'), controller: _pin),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('confirm'),
          onPressed: _busy ? null : _confirm,
          child: Text(action),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      ],
    );
  }
}

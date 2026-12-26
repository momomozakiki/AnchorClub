import 'package:material_ui/material_ui.dart';

import '../access.dart';
import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';
import '../theme.dart';
import '../widgets.dart';
import 'admin_dialogs.dart';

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

  /// Giving points needs a reason from the club's list. Null: there is no list, so nothing is asked.
  List<PointReason>? _reasons;
  bool _reasonsDown = false;
  String? _reason;

  /// What was sent, for the answer and for a retry.
  String? _sent;

  /// For an admin on a Receive code: top up (true) or pay from my own points (false).
  bool _topUp = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_preview == null) _load();
  }

  Future<void> _load() async {
    final r = await AppScope.apiOf(context).preview(widget.code);
    if (r['can_top_up'] == true && mounted) await _loadReasons();
    if (mounted) setState(() => _preview = r);
  }

  Future<void> _loadReasons() async {
    List<PointReason>? list;
    var down = false;
    try {
      list = await AppScope.apiOf(context).reasons();
    } catch (_) {
      down = true;
    }
    if (!mounted) return;
    setState(() {
      _reasons = list;
      _reasonsDown = down;
    });
  }

  /// 'pay', 'collect', 'top_up' or 'give_stock'.
  String _mode(PointsResult p) {
    final action = p['action'] as String?;
    if (action == 'give_stock') return 'give_stock';
    if (action == 'pay' && p['can_top_up'] == true && _topUp) return 'top_up';
    return action ?? 'pay';
  }

  /// After a lost answer only the same payment can be repeated safely, so the choice is fixed then.
  bool get _fixed => _busy || _key.unsure;

  String _currentMode(PointsResult p) => _fixed || _done != null ? _sent! : _mode(p);

  Future<void> _confirm() async {
    final p = _preview!;
    final api = AppScope.apiOf(context);
    final mode = _currentMode(p);
    final needsPin = mode != 'collect';
    if (needsPin && !RegExp(r'^\d{6}$').hasMatch(_pin.text)) {
      showMessage(context, 'Enter your 6-digit points PIN.');
      return;
    }
    if (mode == 'top_up' && (_reasonsDown || (_reasons != null && _reason == null))) {
      showMessage(context, 'Choose a reason.');
      return;
    }
    setState(() {
      _sent = mode;
      _busy = true;
    });
    final PointsResult r;
    switch (mode) {
      case 'collect':
        r = await api.claim(widget.code, _key.value);
      case 'top_up':
        r = await api.topupPay(widget.code, _pin.text, _key.value, reason: _reason);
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
    // A lost connection is explained above the button, where it stays.
    if (!r.ok && r.error != 'network') showMessage(context, r.message);
  }

  /// Where to see whether the points moved. Points a Super Admin creates are not in their own History.
  String _whereToLook(PointsResult p) =>
      p['is_super_admin'] == true && (_sent == 'top_up' || _sent == 'give_stock') ? 'the member\'s points in Admin' : 'History';

  /// Back or Cancel while [PopScope] holds this screen.
  Future<void> _tryToLeave() async {
    if (_busy) {
      showMessage(context, 'Please wait for the answer.');
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave without an answer?'),
        content: Text('This may have gone through. Look at ${_whereToLook(_preview!)} first, before you do it again '
            'another way. Trying again on this screen is safe.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    return PopScope(
      canPop: !_fixed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _tryToLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Confirm')),
        body: p == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: !p.ok
                    ? [_message(p.message, ok: false)]
                    // Said before the PIN is asked. Servers before database step 014 don't send can_send.
                    : _done == null && !_fixed && _mode(p) == 'pay' && p['can_send'] == false
                    ? [_message(Access.sendOff, ok: false)]
                    : _done != null
                        ? [_doneMessage(p, _done!)]
                        : _ask(p),
              ),
      ),
    );
  }

  Widget _doneMessage(PointsResult p, PointsResult done) {
    final amount = formatPoints(p['amount'] as num);
    switch (_currentMode(p)) {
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

  Widget _message(String text, {required bool ok, num? balance, String? extra}) => ResultView(
        icon: ok ? Icons.check : Icons.priority_high,
        button: 'Done',
        onButton: () => Navigator.of(context).pop(true),
        children: [
          Text(text,
              key: const Key('confirm-result'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (balance != null) Text('Balance now: ${balanceText(context, balance)} points', textAlign: TextAlign.center),
          if (extra != null) Text(extra, textAlign: TextAlign.center),
        ],
      );

  List<Widget> _ask(PointsResult p) {
    final mode = _currentMode(p);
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
    return [
      SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(action,
              key: const Key('confirm-title'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, fontFeatures: tabular)),
          const SizedBox(height: 8),
          // The server's own text, always with the registered name and Earth Card ID No.
          Text(mode == 'collect' ? 'From ${p['other']}' : 'To ${p['other']}',
              textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
          if (note != null && note.isNotEmpty) Text('Note: $note', textAlign: TextAlign.center),
        ]),
      ),
      if (p['action'] == 'pay' && p['can_top_up'] == true && p['can_send'] != false) ...[
        SegmentedButton<bool>(
          key: const Key('topup-or-pay'),
          segments: [
            ButtonSegment(value: true, label: Text(superAdmin ? 'Top up' : 'Top up from stock')),
            const ButtonSegment(value: false, label: Text('Pay from my points')),
          ],
          selected: {_topUp},
          onSelectionChanged: _fixed ? null : (v) => setState(() => _topUp = v.first),
        ),
        const SizedBox(height: 14),
      ],
      Text(explain),
      const SizedBox(height: 14),
      if (mode == 'top_up' && _reasonsDown)
        NoticeCard('Couldn\'t load the reasons for giving points.',
            icon: Icons.cloud_off_outlined, action: 'Try again', onAction: _loadReasons)
      else if (mode == 'top_up' && _reasons != null) ...[
        ReasonField(
            key: const Key('reason'),
            reasons: _reasons!,
            value: _reason,
            // After a lost answer only the same top-up can be repeated safely.
            onChanged: _fixed ? null : (r) => setState(() => _reason = r.label)),
        const SizedBox(height: 14),
      ],
      if (mode != 'collect') PinField(key: const Key('pin'), controller: _pin, enabled: !_busy),
      const SizedBox(height: 20),
      if (_busy)
        const Padding(padding: EdgeInsets.only(bottom: 14), child: LinearProgressIndicator())
      else if (_key.unsure)
        NoticeCard(
          'We couldn\'t reach AnchorClub, so this may have gone through. Trying again on this screen is safe: '
          'the points can\'t move twice. If you leave, look at ${_whereToLook(p)} first.',
          textKey: const Key('unsure'),
          icon: Icons.cloud_off_outlined,
        ),
      FilledButton(
        key: const Key('confirm'),
        onPressed: _busy ? null : _confirm,
        child: Text(action, textAlign: TextAlign.center),
      ),
      TextButton(onPressed: _busy ? null : () => Navigator.of(context).maybePop(), child: const Text('Cancel')),
    ];
  }
}

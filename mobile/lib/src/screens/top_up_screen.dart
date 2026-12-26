import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../code_view.dart';
import '../format.dart';
import '../make_code.dart';
import '../points_api.dart';
import '../theme.dart';
import '../widgets.dart';

/// "Top up my own points", which an admin opens from the Top up tab.
class TopUpScreen extends StatelessWidget {
  const TopUpScreen({super.key, required this.me, required this.onDone});

  final PointsResult me;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Top up my own points')),
        body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [TopUpForm(me: me, onDone: onDone)]),
      );
}

/// The amount to top up. "Show my code" opens the one-time code as a full screen.
class TopUpForm extends StatefulWidget {
  const TopUpForm({super.key, required this.me, required this.onDone});

  final PointsResult me;

  /// Called after a finished top-up.
  final VoidCallback onDone;

  @override
  State<TopUpForm> createState() => _TopUpFormState();
}

class _TopUpFormState extends State<TopUpForm> {
  static const _amounts = [100, 200, 500, 1000, 2000, 5000];

  late final _amount = TextEditingController(text: _allowed(500) ? '500' : '');
  final _note = TextEditingController();
  final _key = RequestKey();
  bool _busy = false;

  num? get _max => widget.me['max_per_transfer'] as num?;
  bool _allowed(int n) => n <= (_max ?? double.infinity);

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    final amount = parsePoints(_amount.text);
    if (amount == null || amount < 1) {
      showMessage(context, 'Enter the number of points to top up.');
      return;
    }
    if (!_allowed(amount)) {
      showMessage(context, 'You can top up at most ${formatPoints(_max!)} points at a time.');
      return;
    }
    setState(() => _busy = true);
    final api = AppScope.apiOf(context);
    final r = await makeCode(
      api: api,
      key: _key,
      amount: amount,
      noteText: _note.text,
      create: api.createRequest,
      stillHere: () => mounted, // they may switch to another tab meanwhile
    );
    final code = r.code;
    if (!mounted) return;
    setState(() => _busy = false);
    if (code == null) {
      showMessage(context, r.problem!);
      return;
    }
    final done = await Navigator.of(context)
        .push(MaterialPageRoute<bool>(builder: (_) => TopUpCodeScreen(code: code)));
    if (done == true && mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SoftCard(
            child: Column(children: [
              const ExcludeSemantics(
                child: Text('Points', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.mute)),
              ),
              Semantics(
                label: 'Points to top up',
                child: TextField(
                  key: const Key('amount'),
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: AppColors.navy, fontFeatures: tabular),
                  decoration: const InputDecoration(
                    hintText: '0',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (_) => setState(() {}), // the matching amount below lights up
                ),
              ),
            ]),
          ),
          _chips(),
          const SizedBox(height: 16),
          TextField(
            key: const Key('note'),
            controller: _note,
            maxLength: 50,
            decoration: const InputDecoration(labelText: 'Note (optional)'),
          ),
          const SizedBox(height: 8),
          FilledButton(key: const Key('make'), onPressed: _busy ? null : _make, child: const Text('Show my code')),
        ],
      );

  Widget _chips() {
    final chosen = parsePoints(_amount.text);
    return LayoutBuilder(
      builder: (_, box) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final n in _amounts.where(_allowed))
          SizedBox(
            width: (box.maxWidth - 16) / 3,
            child: Semantics(
              selected: n == chosen,
              child: OutlinedButton(
                key: Key('chip-$n'),
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  backgroundColor: n == chosen ? AppColors.blue : Colors.white,
                  foregroundColor: n == chosen ? Colors.white : AppColors.navy,
                ),
                onPressed: () => setState(() => _amount.text = formatPoints(n)),
                child: Text(formatPoints(n)),
              ),
            ),
          ),
      ]),
    );
  }
}

/// The one-time code for a club admin to scan, then the new balance. It is the same code as Receive,
/// so another member could pay it too; nothing here says who did. Closes with true once it was used.
class TopUpCodeScreen extends StatefulWidget {
  const TopUpCodeScreen({super.key, required this.code});

  final MadeCode code;

  @override
  State<TopUpCodeScreen> createState() => _TopUpCodeScreenState();
}

class _TopUpCodeScreenState extends State<TopUpCodeScreen> {
  bool _used = false;

  /// The balance read after the code was used; null while asking or when that failed.
  num? _balance;
  bool _balanceFailed = false;

  Future<void> _onUsed() async {
    setState(() => _used = true);
    final me = await AppScope.apiOf(context).my();
    if (!mounted) return;
    setState(() {
      _balance = me.ok ? me['balance'] as num? : null;
      _balanceFailed = _balance == null;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Top up')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: _used
              ? _success()
              : CodeView(
                  codeId: widget.code.id,
                  qr: widget.code.qr,
                  expiresAt: widget.code.expires,
                  headline: 'Top up ${formatPoints(widget.code.amount)} points',
                  explain: 'Show this to a club admin. It works once.',
                  onUsed: _onUsed,
                ),
        ),
      );

  Widget _success() {
    final balance = _balance;
    return ResultView(
      key: const Key('topup-done'),
      icon: Icons.check,
      big: '+${formatPoints(widget.code.amount)} points',
      button: 'Done',
      onButton: () => Navigator.of(context).pop(true),
      children: [
        const Text('The points are in your balance.', textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text(
          balance != null
              ? 'New balance: ${balanceText(context, balance)} points'
              : _balanceFailed
                  ? 'Couldn\'t read your new balance. Pull down on Home to see it.'
                  : 'Reading your new balance...',
          key: const Key('new-balance'),
          textAlign: TextAlign.center,
          semanticsLabel: balance != null && AppScope.balanceHiddenOf(context) ? 'New balance hidden' : null,
          style: const TextStyle(color: AppColors.mute, fontFeatures: tabular),
        ),
      ],
    );
  }
}

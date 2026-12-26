import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';
import '../rewards_api.dart';
import '../theme.dart';
import '../widgets.dart';
import 'reward_screen.dart';

/// At the counter: what a member's code is, then confirm that it is used. For staff, and for the owner of a partner
/// company with its own offers. Opened with a scanned code, or empty to type one.
class CounterScreen extends StatefulWidget {
  const CounterScreen({super.key, this.code});

  final String? code;

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen> {
  final _typed = TextEditingController();
  bool _started = false;
  bool _busy = false;
  Claim? _found;

  /// Why there is nothing to confirm, or null.
  String? _problem;
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.code != null) _look(widget.code!);
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<PointsResult> _ask(Future<PointsResult> Function(RewardsApi api) call) async {
    setState(() => _busy = true);
    final r = await call(AppScope.rewardsOf(context));
    if (mounted) setState(() => _busy = false);
    return r;
  }

  Future<void> _look(String code) async {
    if (_busy) return;
    setState(() => _found = _problem = null);
    final r = await _ask((api) => api.look(code));
    if (!mounted) return;
    setState(() {
      _found = r.ok ? claimOf(r) : null;
      _problem = r.ok ? null : r.message;
    });
  }

  Future<void> _confirm() async {
    final code = _found!.code;
    if (_busy) return;
    final r = await _ask((api) => api.confirm(code));
    if (!mounted) return;
    if (r.ok) {
      setState(() => _done = true);
      return;
    }
    // Shows how it stands now: after a lost answer it may be used already.
    await _look(code);
    if (mounted) showMessage(context, r.message);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Confirm a code')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + MediaQuery.paddingOf(context).bottom),
          children: _done
              ? [
                  ResultView(
                    icon: Icons.check,
                    button: 'Done',
                    onButton: () => Navigator.of(context).pop(),
                    children: [
                      Text('Confirmed: ${_found!.title}${_found!.who.isEmpty ? '' : ' for ${_found!.who}'}.',
                          key: const Key('counter-done'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const Text('Hand it over now. The code can\'t be used again.', textAlign: TextAlign.center),
                    ],
                  ),
                ]
              : [
                  if (widget.code == null) ...[
                    const Text('Type the 8 characters under the member\'s code, or use Scan in the bar.'),
                    const SizedBox(height: 14),
                    TextField(
                      key: const Key('counter-code'),
                      controller: _typed,
                      textCapitalization: TextCapitalization.characters,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(labelText: 'Code', hintText: 'ABCD-EFGH'),
                      onSubmitted: _look,
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                        key: const Key('counter-look'),
                        onPressed: _busy ? null : () => _look(_typed.text),
                        child: const Text('Check the code')),
                    const SizedBox(height: 14),
                  ],
                  if (_busy) const LinearProgressIndicator(),
                  if (_problem != null)
                    NoticeCard(_problem!,
                        textKey: const Key('counter-problem'),
                        action: widget.code == null ? null : 'Try again',
                        onAction: widget.code == null ? null : () => _look(widget.code!)),
                  if (_found != null) ..._claim(_found!),
                ],
        ),
      );

  List<Widget> _claim(Claim c) => [
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
            Text(c.title, key: const Key('counter-title'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Tag(c.state.label),
            if (c.who.isNotEmpty) Text(c.who, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('${c.from}. Use it by ${dayText(c.useBy)}. Swapped for ${formatPoints(c.points)} points.',
                style: const TextStyle(color: AppColors.mute)),
            ...labelled('How to use it', c.howToUse),
          ]),
        ),
        if (c.whyNot.isNotEmpty)
          NoticeCard(c.whyNot, textKey: const Key('counter-problem'), icon: Icons.priority_high)
        else
          FilledButton(key: const Key('counter-confirm'), onPressed: _busy ? null : _confirm, child: const Text('Confirm it is used')),
      ];
}

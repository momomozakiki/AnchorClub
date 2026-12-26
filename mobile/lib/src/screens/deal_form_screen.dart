import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../introductions_api.dart';
import '../rewards_api.dart' show dayText;
import '../theme.dart';
import '../widgets.dart';

/// Kept while the app is open, so saving again after a lost answer is still the same deal.
final _keys = RequestKeys();

/// Records a deal with a member they were introduced to, or corrects one. Closes with what to tell the member.
class DealFormScreen extends StatefulWidget {
  const DealFormScreen({super.key, required this.home, this.introductionId, this.old});

  final DealsHome home;
  final String? introductionId;

  /// Null for a new one.
  final Deal? old;

  @override
  State<DealFormScreen> createState() => _DealFormScreenState();
}

class _DealFormScreenState extends State<DealFormScreen> {
  late final _what = TextEditingController(text: widget.old?.what);
  late final _amount = TextEditingController(text: widget.old?.amount);
  late String _currency = widget.old?.currency ?? widget.home.currencies.firstOrNull?.code ?? 'SGD';
  late String _day = widget.old?.day ?? widget.home.today;
  late bool? _iSold = widget.old?.iSold;
  late String? _who = widget.old?.introductionId ??
      widget.introductionId ??
      (widget.home.pairs.length == 1 ? widget.home.pairs.single.introductionId : null);
  Map<String, String> _problems = const {};
  String? _problem;
  bool _busy = false;

  Pair? get _pair => widget.home.pairs.where((p) => p.introductionId == _who).firstOrNull;
  String get _other => widget.old?.other ?? _pair?.other ?? 'the other member';

  @override
  void dispose() {
    _what.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final last = DateTime.parse(widget.home.today), since = _pair?.since ?? '';
    final first = since.isEmpty ? DateTime(2026) : DateTime.parse(since);
    final now = DateTime.tryParse(_day) ?? last;
    final d = await showDatePicker(context: context, firstDate: first, lastDate: last, initialDate: now.isBefore(first) ? first : now);
    if (d == null) return;
    setState(() => _day = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
  }

  Future<void> _send() async {
    final draft = (what: _what.text.trim(), amount: _amount.text.trim(), currency: _currency, day: _day, iSold: _iSold);
    setState(() {
      _problems = {
        if (_who == null) 'who': 'Choose who the deal is with.',
        ...dealProblems(draft, widget.home.currencies, widget.home.today, _pair?.since ?? ''),
      };
      _problem = _problems.isEmpty ? null : 'Please mend the boxes marked in red.';
    });
    if (_problems.isNotEmpty) return;
    setState(() => _busy = true);
    final key = _keys.of('${widget.old?.id} ${widget.old?.rev} $_who $draft');
    final r = await AppScope.introductionsOf(context).saveDeal(widget.old, _who!, draft, key.value);
    key.after(r.ok ? null : r.error);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop('${widget.old == null ? 'Recorded' : 'Corrected'}. $_other is asked to confirm it.');
    } else {
      setState(() {
        _busy = false;
        _problem = r.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    return Scaffold(
      appBar: AppBar(title: Text(widget.old == null ? 'Record a deal' : 'Correct ${widget.old!.number}')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (widget.old == null)
            DropdownButtonFormField<String>(
              key: const Key('deal-who'),
              initialValue: _who,
              isExpanded: true,
              decoration: InputDecoration(labelText: 'With', errorText: _problems['who']),
              items: [
                for (final p in widget.home.pairs)
                  DropdownMenuItem(value: p.introductionId, child: Text('${p.other} (${dayText(p.since)})', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _who = v),
            )
          else
            Text('With $_other'),
          gap,
          TextField(
              key: const Key('deal-what'),
              controller: _what,
              maxLength: 120,
              decoration: InputDecoration(labelText: 'What it is for', hintText: 'Office renovation', counterText: '', errorText: _problems['what'])),
          gap,
          DropdownButtonFormField<String>(
            key: const Key('deal-currency'),
            initialValue: _currency,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Currency'),
            items: [for (final c in widget.home.currencies) DropdownMenuItem(value: c.code, child: Text('${c.code}, ${c.label}', overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _currency = v ?? _currency),
          ),
          gap,
          TextField(
              key: const Key('deal-amount'),
              controller: _amount,
              maxLength: 24,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Amount', hintText: '12,500.00', counterText: '', errorText: _problems['amount'], errorMaxLines: 3)),
          gap,
          SoftCard.list(
              child: MenuRow(key: const Key('deal-day'), icon: Icons.event_outlined, title: 'Day agreed', value: dayText(_day), subtitle: _problems['day'], onTap: _pickDay)),
          SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Who provides it and gets paid?', style: TextStyle(fontWeight: FontWeight.w700)),
              RadioGroup<bool>(
                groupValue: _iSold,
                onChanged: (v) => setState(() => _iSold = v),
                child: Column(children: [
                  const RadioListTile(key: Key('seller-me'), value: true, title: Text('I do'), contentPadding: EdgeInsets.zero),
                  RadioListTile(key: const Key('seller-other'), value: false, title: Text(_other), contentPadding: EdgeInsets.zero),
                ]),
              ),
              if (_problems['seller'] != null) Text(_problems['seller']!, style: const TextStyle(fontSize: 12, color: AppColors.red)),
            ]),
          ),
          Text(
              '$_other is asked to confirm it. The club\'s staff who handle deals see it too, for the club\'s commission. Nobody else does, not even whoever introduced you.',
              style: const TextStyle(fontSize: 12, color: AppColors.mute)),
          gap,
          if (_problem != null) NoticeCard(_problem!, textKey: const Key('deal-problem'), icon: Icons.error_outline),
          FilledButton(key: const Key('deal-send'), onPressed: _busy ? null : _send, child: Text(widget.old == null ? 'Record it' : 'Save and ask again')),
        ],
      ),
    );
  }
}

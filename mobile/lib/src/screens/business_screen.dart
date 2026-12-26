import 'dart:async' show AsyncError;

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../contact_links.dart';
import '../format.dart';
import '../introductions_api.dart';
import '../news_links.dart';
import '../points_api.dart';
import '../rewards_api.dart' show dayText;
import '../theme.dart';
import '../widgets.dart';
import 'deal_form_screen.dart';
import 'introduction_form_screen.dart';
import 'share_contact_screen.dart';

/// Introductions between members, and the deals that came from them. Both parts stay for what a member has already,
/// also while the club has turned one off.
class BusinessScreen extends StatefulWidget {
  const BusinessScreen({super.key, this.deals = false, this.byCompany = true, this.openLink = openInBrowser});

  /// Starts on the deals.
  final bool deals;

  /// Member companies is on, so a member can be chosen by their company.
  final bool byCompany;

  /// Opens WhatsApp, the phone or the email app.
  final OpenLink openLink;

  @override
  State<BusinessScreen> createState() => _BusinessScreenState();
}

class _BusinessScreenState extends State<BusinessScreen> {
  late bool _onDeals = widget.deals;
  IntroductionsHome? _home;
  DealsHome? _deals;
  String? _problem;
  bool _busy = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final api = AppScope.introductionsOf(context);
    try {
      final (home, deals) = await (api.home(), api.deals()).wait;
      if (mounted) {
        setState(() {
          _home = home;
          _deals = deals;
        });
      }
    } on ParallelWaitError<Object?, (AsyncError?, AsyncError?)> catch (e) {
      final cause = e.errors.$1?.error ?? e.errors.$2?.error;
      if (!mounted) return;
      final said = cause is ClubError ? cause.message : 'Something went wrong. Please try again.';
      setState(() => _problem = said);
      if (_home != null) showMessage(context, said);
    }
  }

  void _retry() {
    setState(() => _problem = null);
    _load();
  }

  /// Does one thing, then shows how everything stands now.
  Future<void> _act(Future<PointsResult> Function() call, String Function(PointsResult r) done) async {
    setState(() => _busy = true);
    final r = await call();
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(context, r.ok ? done(r) : r.message);
  }

  /// Opens a form. It closes with what to say when something was saved.
  Future<void> _form(Widget screen) async {
    final said = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => screen));
    if (!mounted) return;
    await _load();
    if (said != null && mounted) showMessage(context, said);
  }

  Future<bool> _sure(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
            FilledButton(key: const Key('sure'), onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
          ],
        ),
      ) ==
      true;

  /// Asks for a few words. Null: closed without sending.
  Future<String?> _words(String title, String label, {required int max, int min = 0, required String send}) =>
      showDialog<String>(context: context, builder: (_) => _WordsDialog(title: title, label: label, max: max, min: min, send: send));

  Future<void> _contact(ContactWay way) async {
    var opened = false;
    try {
      opened = await widget.openLink(way.link);
    } catch (_) {
      // No app for it on this phone; the message below gives the number or address instead.
    }
    if (!opened && mounted) showMessage(context, 'Couldn\'t open ${way.label}. Use ${way.text} instead.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Introductions and deals')),
        body: LoadView(
          ready: _home != null,
          problem: _problem,
          onRetry: _retry,
          builder: (_) => RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                SegmentedButton<bool>(
                  key: const Key('business-part'),
                  segments: const [
                    ButtonSegment(value: false, label: Text('Introductions')),
                    ButtonSegment(value: true, label: Text('Deals')),
                  ],
                  selected: {_onDeals},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) => setState(() => _onDeals = v.first),
                ),
                const SizedBox(height: 14),
                ..._onDeals ? _dealList(_deals!) : _introductionList(_home!),
              ],
            ),
          ),
        ),
      );

  Widget _button(String key, String label, VoidCallback onPressed) =>
      TextButton(key: Key(key), onPressed: _busy ? null : onPressed, child: Text(label));

  Widget _head(String title, String tag) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        const SizedBox(height: 6),
        Tag(tag),
        const SizedBox(height: 8),
      ]);

  // --- Introductions ---------------------------------------------------------------------------------------------------

  List<Widget> _introductionList(IntroductionsHome home) {
    final now = home.list.where((i) => i.state != IntroductionState.over), past = home.list.where((i) => i.state == IntroductionState.over);
    return [
      const Text('Bring two members together. They get each other\'s contact details only after both say yes.'),
      const SizedBox(height: 14),
      if (home.canStart)
        FilledButton(
            key: const Key('introduce'),
            onPressed: _busy ? null : () => _form(IntroductionFormScreen(byCompany: widget.byCompany)),
            child: const Text('Introduce members'))
      else
        const NoticeCard('Introductions are turned off by the club for now. Those you have stay here.', textKey: Key('introductions-off')),
      const SizedBox(height: 14),
      if (home.list.isEmpty) const SoftCard(child: Text('None yet. Do you know two members who should meet?')),
      for (final i in now) _introduction(i, home.canStart),
      if (past.isNotEmpty) const CardHeading('Earlier'),
      for (final i in past) _introduction(i, home.canStart),
    ];
  }

  Widget _introduction(Introduction i, bool canAnswer) {
    final api = AppScope.introductionsOf(context);
    final who = i.name.isEmpty ? i.other : i.name;
    return SoftCard(
      key: Key('intro-${i.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _head(i.title, i.status.tag),
        Text(i.status.text),
        if (i.why.isNotEmpty) ...[const SizedBox(height: 6), Text('“${i.why}”', style: const TextStyle(color: AppColors.mute))],
        if (i.state == IntroductionState.answer || i.state == IntroductionState.waiting) ...[
          const SizedBox(height: 6),
          Text('Open until ${dayText(i.answerBy)}', style: const TextStyle(fontSize: 12, color: AppColors.mute)),
        ],
        if (i.contact != null)
          ...withLines([
            for (final w in personWays(i.contact!))
              MenuRow(key: Key('reach-${w.key}-${i.id}'), icon: w.icon, title: w.label, subtitle: w.text, onTap: () => _contact(w)),
          ]),
        for (final t in i.thanks) Text('${t.who} said thank you${t.words.isEmpty ? '' : ': “${t.words}”'}'),
        if (i.thanked) const Text('You said thank you.', style: TextStyle(fontSize: 12, color: AppColors.mute)),
        if (i.state == IntroductionState.answer) ...[
          const SizedBox(height: 8),
          if (canAnswer)
            FilledButton(
                key: Key('yes-${i.id}'),
                onPressed: _busy ? null : () => _form(ShareContactScreen(id: i.id, other: who, first: true)),
                child: const Text('Yes, introduce us'))
          else
            const Text('Introductions are turned off for now, so a yes has to wait.'),
        ],
        Wrap(children: [
          if (i.state == IntroductionState.answer)
            _button('no-${i.id}', 'No, thank you', () async {
              if (await _sure('Say no?', 'Nobody is told that it was you.', 'Say no')) {
                await _act(() => api.close(i.id), (_) => 'You said no. Nobody is told that it was you.');
              }
            }),
          if (i.state == IntroductionState.waiting)
            _button('back-${i.id}', 'Take it back', () async {
              if (await _sure('Take it back?', 'Nobody gets any contact details.', 'Take it back')) {
                await _act(() => api.close(i.id), (_) => 'Taken back. No contact details were shared.');
              }
            }),
          if (i.canDeal)
            _button('deal-${i.id}', 'Record a deal', () => _form(DealFormScreen(home: _deals!, introductionId: i.id))),
          if (i.canThank)
            _button('thank-${i.id}', 'Say thank you', () async {
              final words = await _words('Thank ${i.from}', 'A few words, optional', max: 200, send: 'Say thank you');
              if (words != null) await _act(() => api.thank(i.id, words), (_) => 'Your thank you is sent.');
            }),
          if (i.state == IntroductionState.met && i.two == null) ...[
            if (canAnswer)
              _button('details-${i.id}', 'Change my details',
                  () => _form(ShareContactScreen(id: i.id, other: who, start: i.myContact))),
            _button('stop-${i.id}', 'Stop sharing', () async {
              if (await _sure('Stop sharing?', 'You and $who no longer see each other\'s contact details here. This can\'t be undone.', 'Stop sharing')) {
                await _act(() => api.close(i.id), (_) => 'You no longer share contact details.');
              }
            }),
          ],
        ]),
      ]),
    );
  }

  // --- Deals -------------------------------------------------------------------------------------------------------------

  List<Widget> _dealList(DealsHome home) => [
        const Text('A record of what you agreed with a member you were introduced to. The club isn\'t part of the deal and takes no payment here.'),
        const SizedBox(height: 14),
        if (!home.canRecord)
          const NoticeCard('Deal records are turned off by the club for now. Those you have stay here.', textKey: Key('deals-off'))
        else if (home.pairs.isNotEmpty)
          FilledButton(key: const Key('record-deal'), onPressed: _busy ? null : () => _form(DealFormScreen(home: home)), child: const Text('Record a deal')),
        const SizedBox(height: 14),
        if (home.deals.isEmpty)
          SoftCard(child: Text(home.pairs.isEmpty ? 'No deals yet. You can record one after you were introduced to a member.' : 'No deals yet.')),
        for (final d in home.deals) _deal(d, home),
      ];

  Widget _deal(Deal d, DealsHome home) {
    final api = AppScope.introductionsOf(context);
    return SoftCard(
      key: Key('deal-card-${d.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _head(d.what, d.status.tag),
        Text(moneyText(d.amount, d.currency), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
            '${d.iSold ? 'You provide it to ${d.other}, who pays you.' : '${d.other} provides it, and you pay them.'} '
            'Agreed on ${dayText(d.day)}. ${d.number}',
            style: const TextStyle(fontSize: 13, color: AppColors.mute)),
        const SizedBox(height: 8),
        Text(d.status.text),
        if (d.state == 'confirm' || d.saidWrong) ...[
          const SizedBox(height: 8),
          FilledButton(
              key: Key('confirm-${d.id}'),
              onPressed: _busy ? null : () => _act(() => api.answerDeal(d, 'confirm'), (_) => 'Confirmed.'),
              child: const Text('Yes, this is right')),
        ],
        Wrap(children: [
          if (d.state == 'confirm')
            _button('wrong-${d.id}', 'Something is wrong', () async {
              final words = await _words('What is wrong?', '${d.other} and the club can read it', max: 200, min: 3, send: 'Send');
              if (words != null) await _act(() => api.answerDeal(d, 'wrong', words), (_) => '${d.other} and the club can read what is wrong.');
            }),
          if (!d.locked) _button('correct-${d.id}', 'Correct it', () => _form(DealFormScreen(home: home, old: d))),
          if (d.canCancel)
            _button('cancel-${d.id}', 'Cancel the record', () async {
              if (await _sure('Cancel this record?', 'It no longer counts, and this can\'t be undone.', 'Cancel the record')) {
                await _act(() => api.answerDeal(d, 'cancel'), (_) => 'Cancelled.');
              }
            }),
        ]),
        if (d.state == 'confirmed')
          const Text('Something not right? Please ask the club to correct it.', style: TextStyle(fontSize: 12, color: AppColors.mute)),
        ExpansionTile(
          key: Key('steps-${d.id}'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          shape: const Border(),
          title: const Text('What happened', style: TextStyle(fontSize: 13)),
          children: [
            for (final h in d.history)
              Text('${h.at == null ? '' : '${formatDate(h.at!)}: '}${d.stepText(h)}', style: const TextStyle(fontSize: 12, color: AppColors.mute)),
          ],
        ),
      ]),
    );
  }
}

/// A question that is answered in words.
class _WordsDialog extends StatefulWidget {
  const _WordsDialog({required this.title, required this.label, required this.max, required this.min, required this.send});

  final String title;
  final String label;
  final int max;
  final int min;
  final String send;

  @override
  State<_WordsDialog> createState() => _WordsDialogState();
}

class _WordsDialogState extends State<_WordsDialog> {
  final _words = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          key: const Key('words'),
          controller: _words,
          autofocus: true,
          maxLength: widget.max,
          minLines: 1,
          maxLines: 4,
          decoration: InputDecoration(labelText: widget.label),
          onChanged: (_) => setState(() {}),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
          FilledButton(
              key: const Key('send-words'),
              onPressed: _words.text.trim().length < widget.min ? null : () => Navigator.pop(context, _words.text.trim()),
              child: Text(widget.send)),
        ],
      );
}

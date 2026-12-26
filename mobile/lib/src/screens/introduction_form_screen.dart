import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../companies_api.dart';
import '../company_search.dart';
import '../format.dart';
import '../introductions_api.dart';
import '../theme.dart';
import '../widgets.dart';
import 'share_contact_screen.dart';

/// Kept while the app is open, so sending again after a lost answer is still the same introduction.
final _keys = RequestKeys();

/// Introduces two other members, or (from a company page) this member to its owner. Closes with what to tell the member.
class IntroductionFormScreen extends StatefulWidget {
  const IntroductionFormScreen({super.key, this.to, this.byCompany = true});

  /// The company whose owner this member asks for.
  final Company? to;
  final bool byCompany;

  @override
  State<IntroductionFormScreen> createState() => _IntroductionFormScreenState();
}

class _IntroductionFormScreenState extends State<IntroductionFormScreen> {
  late bool _me = widget.to != null;
  Who? _one;
  late Who? _two = widget.to == null ? null : ByCompany(widget.to!.id, widget.to!.name);
  Contact _contact = const Contact();
  final _why = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  String? get _wrong {
    bool empty(Who? w) => w == null || w is ByCard && (w.card.isEmpty || w.name.isEmpty);
    if (empty(_two) || !_me && empty(_one)) return 'Choose a company, or type the Card ID and the name.';
    if (_why.text.trim().length < 5) return 'Say in a few words why they should meet.';
    if (tellsContact(_why.text)) {
      return 'Leave phone numbers and email addresses out of your words. They get each other\'s details when both have said yes.';
    }
    return _me ? _contact.problem : null;
  }

  Future<void> _send() async {
    setState(() => _problem = _wrong);
    if (_problem != null) return;
    setState(() => _busy = true);
    final one = _me ? null : _one, contact = _me ? _contact : null, why = _why.text.trim();
    final key = _keys.of('${one?.toJson()} ${_two!.toJson()} $why ${contact?.toJson()}');
    final r = await AppScope.introductionsOf(context).start(one, _two!, why, contact, key.value);
    key.after(r.ok ? null : r.error);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(_me ? 'Sent. You get each other\'s details when they say yes.' : 'Sent. Both are asked now, and see your name and your words.');
    } else {
      setState(() {
        _busy = false;
        _problem = r.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.to == null ? 'Introduce members' : 'Ask for an introduction')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
          children: [
            if (widget.to == null) ...[
              SegmentedButton<bool>(
                key: const Key('intro-who'),
                segments: const [
                  ButtonSegment(value: false, label: Text('Two others')),
                  ButtonSegment(value: true, label: Text('Me and another')),
                ],
                selected: {_me},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => _me = v.first),
              ),
              const SizedBox(height: 14),
              if (!_me) PickMember(key: const Key('one'), id: 'one', title: 'First member', byCompany: widget.byCompany, onChanged: (w) => _one = w),
              PickMember(key: const Key('two'), id: 'two', title: _me ? 'The other member' : 'Second member', byCompany: widget.byCompany, onChanged: (w) => _two = w),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text('To the owner of ${widget.to!.name}. They see your name and your words.'),
              ),
            TextField(
              key: const Key('why'),
              controller: _why,
              minLines: 2,
              maxLines: 6,
              maxLength: 500,
              decoration: InputDecoration(
                  labelText: _me ? 'What is it about?' : 'Why should they meet?',
                  helperText: '${_me ? 'They read this before they answer.' : 'Both read this and your name before they answer.'} Leave out phone numbers and email addresses.',
                  helperMaxLines: 3),
            ),
            const SizedBox(height: 14),
            if (_me) ContactBoxes(onChanged: (c) => _contact = c),
            if (_problem != null) NoticeCard(_problem!, textKey: const Key('intro-problem'), icon: Icons.error_outline),
            FilledButton(key: const Key('intro-send'), onPressed: _busy ? null : _send, child: Text(_me ? 'Ask' : 'Ask both')),
          ],
        ),
      );
}

/// Chooses a member by their company, or by Card ID and name.
class PickMember extends StatefulWidget {
  const PickMember({super.key, required this.id, required this.title, required this.byCompany, required this.onChanged});

  final String id;
  final String title;
  final bool byCompany;
  final ValueChanged<Who?> onChanged;

  @override
  State<PickMember> createState() => _PickMemberState();
}

class _PickMemberState extends State<PickMember> {
  late bool _company = widget.byCompany;
  ByCompany? _picked;
  final _card = TextEditingController(), _name = TextEditingController();

  @override
  void dispose() {
    _card.dispose();
    _name.dispose();
    super.dispose();
  }

  void _tell() => widget.onChanged(_company ? _picked : ByCard(_card.text.trim(), _name.text.trim()));

  Future<void> _pick() async {
    final c = await Navigator.of(context).push(MaterialPageRoute<Company>(builder: (_) => const _CompanyPicker()));
    if (c == null || !mounted) return;
    setState(() => _picked = ByCompany(c.id, c.name));
    _tell();
  }

  @override
  Widget build(BuildContext context) => SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800)),
          if (widget.byCompany) ...[
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              key: Key('${widget.id}-by'),
              segments: const [
                ButtonSegment(value: true, label: Text('By company')),
                ButtonSegment(value: false, label: Text('By Card ID')),
              ],
              selected: {_company},
              showSelectedIcon: false,
              onSelectionChanged: (v) {
                setState(() => _company = v.first);
                _tell();
              },
            ),
          ],
          const SizedBox(height: 12),
          if (_company)
            OutlinedButton.icon(
                key: Key('${widget.id}-company'),
                onPressed: _pick,
                icon: const Icon(Icons.search),
                label: Text(_picked?.name ?? 'Find a company'))
          else ...[
            TextField(
                key: Key('${widget.id}-card'),
                controller: _card,
                keyboardType: TextInputType.number,
                maxLength: 12,
                decoration: const InputDecoration(labelText: 'Card ID No.', hintText: '00000012', counterText: ''),
                onChanged: (_) => _tell()),
            const SizedBox(height: 12),
            TextField(
                key: Key('${widget.id}-name'),
                controller: _name,
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Name, as on their Earth Card', counterText: ''),
                onChanged: (_) => _tell()),
          ],
        ]),
      );
}

/// The list of member companies, to choose one.
class _CompanyPicker extends StatefulWidget {
  const _CompanyPicker();

  @override
  State<_CompanyPicker> createState() => _CompanyPickerState();
}

class _CompanyPickerState extends State<_CompanyPicker> {
  final _typed = TextEditingController();
  List<CompanyField> _fields = const [];
  List<Company>? _all;
  String? _problem;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await AppScope.companiesOf(context).list();
      if (mounted) {
        setState(() {
          _fields = r.fields;
          _all = [for (final c in r.companies) if (!c.mine) c];
        });
      }
    } on ClubError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  void _retry() {
    setState(() => _problem = null);
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Find a company')),
        body: LoadView(
          ready: _all != null,
          problem: _problem,
          onRetry: _retry,
          builder: (_) {
            final found = searchCompanies(_all!, _fields, _typed.text, '');
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                    key: const Key('pick-search'),
                    controller: _typed,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Profession, service or name', prefixIcon: Icon(Icons.search)),
                    onChanged: (_) => setState(() {})),
              ),
              Expanded(
                child: found.isEmpty
                    ? const Center(child: Text('No company matches. You can also use a Card ID.', style: TextStyle(color: AppColors.mute)))
                    : ListView.builder(
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: found.length,
                        itemBuilder: (_, n) => ListTile(
                            key: Key('pick-${found[n].id}'),
                            title: Text(found[n].name),
                            subtitle: Text(found[n].services.map((s) => s.name).join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () => Navigator.of(context).pop(found[n]))),
              ),
            ]);
          },
        ),
      );
}

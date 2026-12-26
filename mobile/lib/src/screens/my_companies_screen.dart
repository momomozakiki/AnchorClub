import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../companies_api.dart';
import '../theme.dart';
import '../widgets.dart';
import 'company_form_screen.dart';

/// What the member listed and where each company stands.
class MyCompaniesScreen extends StatefulWidget {
  const MyCompaniesScreen({super.key});

  @override
  State<MyCompaniesScreen> createState() => _MyCompaniesScreenState();
}

class _MyCompaniesScreenState extends State<MyCompaniesScreen> {
  List<CompanyField> _fields = const [];
  List<OwnCompany>? _companies;
  int _limit = 1;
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
    try {
      final r = await AppScope.companiesOf(context).mine();
      if (!mounted) return;
      setState(() {
        _fields = r.fields;
        _limit = r.limit;
        _companies = r.companies;
      });
    } on ClubError catch (e) {
      if (!mounted) return;
      setState(() => _problem = e.message);
      if (_companies != null) showMessage(context, e.message);
    }
  }

  void _retry() {
    setState(() => _problem = null);
    _load();
  }

  Future<void> _act(Future<void> Function() call, String done) async {
    setState(() => _busy = true);
    var said = done;
    try {
      await call();
    } on ClubError catch (e) {
      said = e.message;
    }
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(context, said);
  }

  Future<void> _edit(OwnCompany? c) async {
    final state = await Navigator.of(context)
        .push(MaterialPageRoute<CompanyState>(builder: (_) => CompanyFormScreen(fields: _fields, company: c)));
    if (state == null || !mounted) return;
    await _load();
    if (!mounted) return;
    showMessage(context,
        state == CompanyState.approved ? 'Saved. Members see it now.' : 'Sent. Staff check it before members see the new words.');
  }

  Future<bool> _sure(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
            FilledButton(key: const Key('sure'), onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
          ],
        ),
      ) ==
      true;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('My companies')),
        body: LoadView(
          ready: _companies != null,
          problem: _problem,
          onRetry: _retry,
          builder: (_) => RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                const Text('List your company so other members can find it. Staff check it first.'),
                const SizedBox(height: 14),
                for (final c in _companies!) _card(c),
                if (_companies!.length < _limit)
                  FilledButton(
                      key: const Key('add-company'),
                      onPressed: _busy ? null : () => _edit(null),
                      child: Text(_companies!.isEmpty ? 'List my company' : 'Add another company'))
                else
                  Text('You can list up to $_limit companies.'),
              ],
            ),
          ),
        ),
      );

  Widget _card(OwnCompany c) {
    final api = AppScope.companiesOf(context);
    final name = c.latest.name;
    Widget button(String key, String label, VoidCallback onPressed) =>
        TextButton(key: Key('$key-${c.id}'), onPressed: _busy ? null : onPressed, child: Text(label));
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Tag(c.status.tag),
        const SizedBox(height: 8),
        Text(c.status.text, style: const TextStyle(color: AppColors.mute)),
        Wrap(children: [
          button('edit', 'Change', () => _edit(c)),
          if (c.live != null && c.draft != null)
            button('drop', 'Drop my change', () async {
              if (await _sure('Drop your change?', 'Members keep the version they see now.', 'Drop it')) {
                await _act(() => api.save(c.id, c.live!), 'Your change is dropped.');
              }
            }),
          button('hide', c.hidden ? 'Show again' : 'Hide',
              () => _act(() => api.show(c.id, c.hidden), c.hidden ? 'It is no longer hidden.' : 'Hidden. Members can\'t see it.')),
          button('delete', 'Delete', () async {
            if (await _sure('Delete $name?', 'It goes off the list and can\'t be brought back.', 'Delete')) {
              await _act(() => api.delete(c.id), 'Deleted.');
            }
          }),
        ]),
      ]),
    );
  }
}

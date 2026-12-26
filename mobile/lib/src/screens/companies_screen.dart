import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../companies_api.dart';
import '../company_search.dart';
import '../theme.dart';
import '../widgets.dart';
import 'company_screen.dart';
import 'my_companies_screen.dart';

/// Member companies: found by profession, service or name.
class CompaniesScreen extends StatefulWidget {
  const CompaniesScreen({super.key, this.canAsk = false});

  /// The member may ask for an introduction to a company's owner.
  final bool canAsk;

  @override
  State<CompaniesScreen> createState() => _CompaniesScreenState();
}

class _CompaniesScreenState extends State<CompaniesScreen> {
  final _typed = TextEditingController();
  String _field = '';
  List<CompanyField> _fields = const [];
  List<Company>? _companies;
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
      if (!mounted) return;
      setState(() {
        _fields = r.fields;
        _companies = r.companies;
        // The last company of the chosen type may have gone.
        if (!r.companies.any((c) => c.fields.contains(_field))) _field = '';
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

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) _load(); // it may have changed, or gone off view, meanwhile
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Member companies'), actions: [
          TextButton(key: const Key('my-companies'), onPressed: () => _open(const MyCompaniesScreen()), child: const Text('Mine')),
          const SizedBox(width: 8),
        ]),
        body: LoadView(
          ready: _companies != null,
          problem: _problem,
          onRetry: _retry,
          builder: (_) => RefreshIndicator(onRefresh: _load, child: _list()),
        ),
      );

  Widget _list() {
    final all = _companies!;
    final found = searchCompanies(all, _fields, _typed.text, _field);
    final padding = EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom);
    if (all.isEmpty) {
      return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: padding, children: [
        NoticeCard('No companies yet. List yours to be the first.',
            icon: Icons.business_center_outlined, action: 'List my company', onAction: () => _open(const MyCompaniesScreen())),
      ]);
    }
    // Only the rows on screen are built, so a long list stays quick.
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: padding,
      itemCount: found.length + 1,
      itemBuilder: (_, i) => i == 0 ? _top(all, found.length) : _row(found[i - 1]),
    );
  }

  Widget _top(List<Company> all, int found) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const Key('company-search'),
            controller: _typed,
            textInputAction: TextInputAction.search,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Profession, service or name',
              hintText: 'For example: lawyer, catering',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _typed.text.isEmpty
                  ? null
                  : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: () => setState(_typed.clear)),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('company-field-$_field'),
            initialValue: _field,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Type of business'),
            items: [
              DropdownMenuItem(value: '', child: Text('All types (${all.length})')),
              for (final f in fieldCounts(all, _fields))
                DropdownMenuItem(value: f.field.key, child: Text('${f.field.label} (${f.count})', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _field = v ?? ''),
          ),
          const SizedBox(height: 12),
          Text(
            found == 0
                ? 'No company matches. Try another word, or all types.'
                : '$found ${found == 1 ? 'company' : 'companies'}',
            style: const TextStyle(fontSize: 13, color: AppColors.mute),
          ),
        ]),
      );

  Widget _row(Company c) => Semantics(
        button: true,
        child: SoftCard(
          padding: EdgeInsets.zero,
          child: InkWell(
            key: Key('company-${c.id}'),
            onTap: () => _open(CompanyScreen(id: c.id, fields: _fields, canAsk: widget.canAsk)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.mine ? '${c.name} (yours)' : c.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                FieldTags(c.fields, _fields),
                const SizedBox(height: 8),
                Text(c.services.map((s) => s.name).join(', '),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(c.about.replaceAll(RegExp(r'\s+'), ' '),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: AppColors.mute)),
                if (c.area.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(c.area, style: const TextStyle(fontSize: 12, color: AppColors.mute)),
                ],
              ]),
            ),
          ),
        ),
      );
}

/// The types of business of one company, as small labels.
class FieldTags extends StatelessWidget {
  const FieldTags(this.keys, this.fields, {super.key});

  final List<String> keys;
  final List<CompanyField> fields;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 6, runSpacing: 6, children: [for (final l in fieldLabels(keys, fields)) Tag(l)]);
}

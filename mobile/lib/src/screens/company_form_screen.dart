import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../companies_api.dart';
import '../theme.dart';
import '../widgets.dart';

/// Adds a company or changes one. Closes with the answer of the save, or null when nothing was saved.
class CompanyFormScreen extends StatefulWidget {
  const CompanyFormScreen({super.key, required this.fields, this.company});

  final List<CompanyField> fields;

  /// Null for a new one.
  final OwnCompany? company;

  @override
  State<CompanyFormScreen> createState() => _CompanyFormScreenState();
}

const _maxFields = 3, _maxServices = 10;

/// What to mend, by box, in the same words as the website. For the owner's comfort only: the database checks it all.
Map<String, String> companyProblems(Company c) {
  final phone = RegExp(r'^\+[0-9 ().-]+$');
  bool phoneOk(String p) => phone.hasMatch(p) && RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(p.replaceAll(RegExp('[^0-9]'), ''));
  const country = 'Start with + and the country code, like +65 8123 4567.';
  return {
    if (c.name.length < 2) 'name': 'Give the company\'s name.',
    if (c.fields.isEmpty) 'fields': 'Choose at least one.',
    if (c.about.length < 10) 'about': 'Say in a few words what the company does.',
    if (!c.services.any((s) => s.name.length >= 2))
      'services': 'List at least one service.'
    else if (c.services.any((s) => s.name.isEmpty && s.about.isNotEmpty))
      'services': 'Give each service a name.',
    if (c.whatsapp.isNotEmpty && !phoneOk(c.whatsapp)) 'whatsapp': country,
    if (c.phone.isNotEmpty && !phoneOk(c.phone)) 'phone': country,
    if (c.email.isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(c.email)) 'email': 'Check the email address.',
    if ([c.phone, c.whatsapp, c.email, c.website].every((v) => v.isEmpty))
      'contact': 'Give at least one: phone, WhatsApp, email or website.',
  };
}

class _CompanyFormScreenState extends State<CompanyFormScreen> {
  late final _old = widget.company?.latest ?? const Company();
  late final _name = TextEditingController(text: _old.name);
  late final _about = TextEditingController(text: _old.about);
  late final _area = TextEditingController(text: _old.area);
  late final _contactName = TextEditingController(text: _old.contactName);
  late final _phone = TextEditingController(text: _old.phone);
  late final _whatsapp = TextEditingController(text: _old.whatsapp);
  late final _email = TextEditingController(text: _old.email);
  late final _website = TextEditingController(text: _old.website);
  late final _chosen = {..._old.fields};
  late final _services = [for (final s in _old.services.isEmpty ? [(name: '', about: '')] : _old.services) _ServiceText(s)];

  Map<String, String> _problems = const {};
  bool _busy = false;
  bool _touched = false;

  @override
  void dispose() {
    for (final t in [_name, _about, _area, _contactName, _phone, _whatsapp, _email, _website]) {
      t.dispose();
    }
    for (final s in _services) {
      s.dispose();
    }
    super.dispose();
  }

  Company get _typed => Company(
        name: _name.text.trim(),
        fields: [for (final f in widget.fields) if (_chosen.contains(f.key)) f.key],
        about: _about.text.trim(),
        services: [for (final s in _services) (name: s.name.text.trim(), about: s.about.text.trim())],
        area: _area.text.trim(),
        contactName: _contactName.text.trim(),
        phone: _phone.text.trim(),
        whatsapp: _whatsapp.text.trim(),
        email: _email.text.trim(),
        website: _website.text.trim(),
      );

  Future<void> _save() async {
    final company = _typed;
    setState(() => _problems = companyProblems(company));
    if (_problems.isNotEmpty) {
      showMessage(context, _problems.values.first);
      return;
    }
    setState(() => _busy = true);
    try {
      final state = await AppScope.companiesOf(context).save(widget.company?.id, company);
      if (!mounted) return;
      _touched = false;
      Navigator.of(context).pop(state);
    } on ClubError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, e.message);
    }
  }

  void _touch([VoidCallback? change]) => setState(() {
        _touched = true;
        change?.call();
      });

  /// Leaving with something typed asks first.
  Future<void> _leave() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('What you typed here will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          FilledButton(key: const Key('leave'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
        ],
      ),
    );
    if (go == true && mounted) Navigator.of(context).pop();
  }

  Widget _box(String key, String label, TextEditingController text,
          {String? hint, String? help, int? max, int lines = 1, TextInputType? keyboard}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          key: Key('company-$key'),
          controller: text,
          maxLength: max,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 8,
          keyboardType: keyboard ?? (lines == 1 ? null : TextInputType.multiline),
          textCapitalization: keyboard == null ? TextCapitalization.sentences : TextCapitalization.none,
          autocorrect: keyboard == null,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            helperText: help,
            helperMaxLines: 3,
            errorText: _problems[key],
            errorMaxLines: 3,
            counterText: lines == 1 ? '' : null,
          ),
          onChanged: (_) => _touch(),
        ),
      );

  Widget _note(String text, {String? problem}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(problem ?? text,
            style: TextStyle(fontSize: 13, color: problem == null ? AppColors.mute : Theme.of(context).colorScheme.error)),
      );

  @override
  Widget build(BuildContext context) {
    final own = widget.company;
    return PopScope(
      canPop: !_touched,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(own == null ? 'List my company' : 'Change my company')),
        body: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + MediaQuery.paddingOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (own != null && own.note.isNotEmpty) NoticeCard('Staff wrote: “${own.note}”', icon: Icons.feedback_outlined),
            if (own?.live != null)
              _note('Members keep seeing the approved version until staff check your new words. A phone, WhatsApp or email '
                  'you change works at once, and so does removing a contact detail.'),
            _box('name', 'Company name', _name, max: 80),
            const CardHeading('Type of business'),
            _note('Members look here first. Choose up to $_maxFields.', problem: _problems['fields']),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final f in widget.fields)
                FilterChip(
                  key: Key('field-${f.key}'),
                  label: Text(f.label),
                  selected: _chosen.contains(f.key),
                  onSelected: _chosen.contains(f.key) || _chosen.length < _maxFields
                      ? (on) => _touch(() => on ? _chosen.add(f.key) : _chosen.remove(f.key))
                      : null,
                ),
            ]),
            const SizedBox(height: 18),
            _box('about', 'What the company does', _about, max: 1000, lines: 3),
            const CardHeading('Services'),
            _note('What a member can ask you for. Up to $_maxServices.', problem: _problems['services']),
            for (final (i, s) in _services.indexed) _service(i, s),
            if (_services.length < _maxServices)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    key: const Key('add-service'),
                    onPressed: () => _touch(() => _services.add(_ServiceText((name: '', about: '')))),
                    icon: const Icon(Icons.add),
                    label: const Text('Add a service')),
              ),
            const SizedBox(height: 8),
            _box('area', 'Where you work, optional', _area, hint: 'Singapore and Johor', max: 80),
            const CardHeading('Contact details'),
            _note(
                'Members see exactly what you fill in here. Leave a box empty to keep it private. '
                'Your member name, phone and email are never shown by themselves.',
                problem: _problems['contact']),
            _box('whatsapp', 'WhatsApp', _whatsapp, hint: '+65 8123 4567', keyboard: TextInputType.phone, max: 30),
            _box('phone', 'Phone', _phone, hint: '+65 6123 4567', keyboard: TextInputType.phone, max: 30),
            _box('email', 'Email', _email, keyboard: TextInputType.emailAddress, max: 254),
            _box('website', 'Website', _website, hint: 'www.example.com', keyboard: TextInputType.url, max: 200),
            _box('contact-name', 'Contact person', _contactName, max: 60),
            FilledButton(
                key: const Key('save-company'),
                onPressed: _busy ? null : _save,
                child: Text(_busy ? 'Saving…' : own?.live != null ? 'Save' : 'Send for a check')),
          ]),
        ),
      ),
    );
  }

  Widget _service(int i, _ServiceText s) => SoftCard(
        key: ObjectKey(s),
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(children: [
              TextField(
                key: Key('service-$i'),
                controller: s.name,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: 'Service ${i + 1}', counterText: ''),
                onChanged: (_) => _touch(),
              ),
              const SizedBox(height: 10),
              TextField(
                key: Key('service-about-$i'),
                controller: s.about,
                maxLength: 200,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'A few words, optional', counterText: ''),
                onChanged: (_) => _touch(),
              ),
              const SizedBox(height: 12),
            ]),
          ),
          IconButton(
            tooltip: 'Remove service ${i + 1}',
            icon: const Icon(Icons.close),
            onPressed: _services.length == 1
                ? null
                : () {
                    _touch(() => _services.remove(s));
                    // Its two boxes are still on screen until the next frame.
                    WidgetsBinding.instance.addPostFrameCallback((_) => s.dispose());
                  },
          ),
        ]),
      );
}

class _ServiceText {
  _ServiceText(Service s)
      : name = TextEditingController(text: s.name),
        about = TextEditingController(text: s.about);
  final TextEditingController name;
  final TextEditingController about;

  void dispose() {
    name.dispose();
    about.dispose();
  }
}

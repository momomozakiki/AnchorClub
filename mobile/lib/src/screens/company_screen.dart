import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../companies_api.dart';
import '../contact_links.dart';
import '../news_links.dart';
import '../theme.dart';
import '../widgets.dart';
import 'companies_screen.dart';
import 'introduction_form_screen.dart';

/// One company, with the contact details its owner chose to show. They are asked for only here.
class CompanyScreen extends StatefulWidget {
  const CompanyScreen({super.key, required this.id, required this.fields, this.canAsk = false, this.openLink = openInBrowser});

  final String id;
  final List<CompanyField> fields;

  /// The member may ask for an introduction to its owner.
  final bool canAsk;

  /// Opens WhatsApp, the phone, the email app or the browser.
  final OpenLink openLink;

  @override
  State<CompanyScreen> createState() => _CompanyScreenState();
}

class _CompanyScreenState extends State<CompanyScreen> {
  Company? _company;
  String? _problem;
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
      final c = await AppScope.companiesOf(context).open(widget.id);
      if (mounted) setState(() => _company = c);
    } on ClubError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  void _retry() {
    setState(() => _problem = null);
    _load();
  }

  Future<void> _ask(Company c) async {
    final said = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => IntroductionFormScreen(to: c)));
    if (said != null && mounted) showMessage(context, said);
  }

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
        appBar: AppBar(title: const Text('Company')),
        body: LoadView(ready: _company != null, problem: _problem, onRetry: _retry, builder: (_) => _body(_company!)),
      );

  Widget _body(Company c) => ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (c.mine) const NoticeCard('This is your company, as members see it.'),
          SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text(c.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
              const SizedBox(height: 8),
              FieldTags(c.fields, widget.fields),
              if (c.area.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Works in: ${c.area}', style: const TextStyle(fontSize: 13, color: AppColors.mute)),
              ],
              const SizedBox(height: 12),
              Text(c.about),
            ]),
          ),
          CardHeading(c.contactName.isEmpty ? 'Contact' : 'Contact: ${c.contactName}'),
          SoftCard.list(
            child: Column(
              children: withLines([
                for (final w in contactWays(c))
                  MenuRow(key: Key('contact-${w.key}'), icon: w.icon, title: w.label, subtitle: w.text, onTap: () => _contact(w)),
              ]),
            ),
          ),
          if (widget.canAsk && !c.mine)
            NoticeCard('Want to meet the owner in person? You get each other\'s details when they say yes.',
                icon: Icons.handshake_outlined, action: 'Ask for an introduction', onAction: () => _ask(c)),
          const CardHeading('Services'),
          SoftCard.list(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: withLines([
                for (final s in c.services)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (s.about.isNotEmpty) Text(s.about, style: const TextStyle(fontSize: 13, color: AppColors.mute)),
                    ]),
                  ),
              ]),
            ),
          ),
          const Text('You deal with the company directly. The club doesn\'t take part in the sale or the payment.',
              style: TextStyle(fontSize: 12, color: AppColors.mute)),
        ],
      );
}

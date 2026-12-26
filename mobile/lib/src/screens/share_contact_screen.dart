import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../introductions_api.dart';
import '../theme.dart';
import '../widgets.dart';

/// The three boxes with what this member shares. Starts from their own account, and they decide about each one.
class ContactBoxes extends StatefulWidget {
  const ContactBoxes({super.key, this.start, required this.onChanged});

  /// What they shared before. Null: their own phone and email.
  final Contact? start;
  final ValueChanged<Contact> onChanged;

  @override
  State<ContactBoxes> createState() => _ContactBoxesState();
}

class _ContactBoxesState extends State<ContactBoxes> {
  late final _phone = TextEditingController(text: widget.start?.phone);
  late final _whatsapp = TextEditingController(text: widget.start?.whatsapp);
  late final _email = TextEditingController(text: widget.start?.email);
  bool _started = false;
  bool _touched = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.start == null) _fill();
  }

  Future<void> _fill() async {
    final own = await AppScope.introductionsOf(context).ownContact();
    if (!mounted || _touched) return;
    _phone.text = own.phone;
    _email.text = own.email;
    _tell();
  }

  void _tell() => widget.onChanged(Contact(phone: _phone.text.trim(), whatsapp: _whatsapp.text.trim(), email: _email.text.trim()));

  @override
  void dispose() {
    _phone.dispose();
    _whatsapp.dispose();
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget box(String key, String label, TextEditingController c, TextInputType type, int max) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            key: Key('share-$key'),
            controller: c,
            keyboardType: type,
            maxLength: max,
            autocorrect: false,
            decoration: InputDecoration(labelText: label, counterText: '', hintText: type == TextInputType.phone ? '+65 8123 4567' : null),
            onChanged: (_) {
              _touched = true;
              _tell();
            },
          ),
        );
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Your details for the other member', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('They get your name and exactly what is in these boxes, and only after both of you said yes. Empty a box to keep it private.',
            style: TextStyle(fontSize: 13, color: AppColors.mute)),
        box('phone', 'Phone', _phone, TextInputType.phone, 30),
        box('whatsapp', 'WhatsApp', _whatsapp, TextInputType.phone, 30),
        box('email', 'Email', _email, TextInputType.emailAddress, 254),
      ]),
    );
  }
}

/// A yes to an introduction, or a change of what is shared. Closes with what to tell the member.
class ShareContactScreen extends StatefulWidget {
  const ShareContactScreen({super.key, required this.id, required this.other, this.start, this.first = false});

  final String id;
  final String other;
  final Contact? start;
  final bool first;

  @override
  State<ShareContactScreen> createState() => _ShareContactScreenState();
}

class _ShareContactScreenState extends State<ShareContactScreen> {
  late Contact _contact = widget.start ?? const Contact();
  String? _problem;
  bool _busy = false;

  Future<void> _send() async {
    setState(() => _problem = _contact.problem);
    if (_problem != null) return;
    setState(() => _busy = true);
    final r = await AppScope.introductionsOf(context).accept(widget.id, _contact);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r['state'] != 'met'
          ? 'Thank you. You get ${widget.other}\'s details as soon as they say yes too.'
          : widget.first
              ? 'You are introduced. Their details are here now.'
              : 'Saved. They see the new details now.');
    } else {
      setState(() {
        _busy = false;
        _problem = r.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.first ? 'Say yes' : 'Change my details')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
          children: [
            if (widget.first) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('To be introduced to ${widget.other}')),
            ContactBoxes(start: widget.start, onChanged: (c) => _contact = c),
            if (_problem != null) NoticeCard(_problem!, textKey: const Key('share-problem'), icon: Icons.error_outline),
            FilledButton(key: const Key('share-send'), onPressed: _busy ? null : _send, child: Text(widget.first ? 'Yes, introduce us' : 'Save')),
          ],
        ),
      );
}

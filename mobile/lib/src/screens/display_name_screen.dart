import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../display_name.dart';
import '../member_data.dart';
import '../my_card.dart';
import '../theme.dart';

/// Changes the name on the member's own card. Everywhere points move, others keep seeing the
/// registered name.
class DisplayNameScreen extends StatefulWidget {
  const DisplayNameScreen({super.key, required this.data});

  final MemberData data;

  @override
  State<DisplayNameScreen> createState() => _DisplayNameScreenState();
}

class _DisplayNameScreenState extends State<DisplayNameScreen> {
  late final _name = TextEditingController(text: widget.data.displayName ?? '');
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (displayNameProblem(_name.text) != null) return; // already shown under the field
    setState(() => _busy = true);
    String? problem;
    try {
      await widget.data.saveDisplayName(cleanDisplayName(_name.text));
    } on ClubError catch (e) {
      problem = e.message;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(context, problem ?? 'Your display name is saved.');
    if (problem == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final registered = widget.data.registeredName;
    final typed = cleanDisplayName(_name.text);
    final problem = displayNameProblem(_name.text);
    return Scaffold(
      appBar: AppBar(title: const Text('Change display name')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          TextField(
            key: const Key('display-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Display name',
              hintText: registered,
              helperText: 'Leave it empty to use your registered name.',
              helperMaxLines: 2,
              // Not maxLength: Flutter counts some emoji as one character where the database counts several.
              counterText: '${displayNameLength(_name.text)} / $displayNameMax',
              errorText: problem,
              errorMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          ListenableBuilder(
            listenable: widget.data,
            builder: (_, _) => MyCard(widget.data, name: typed.isEmpty ? registered : typed),
          ),
          const SizedBox(height: 18),
          FilledButton(
              key: const Key('save-name'), onPressed: _busy || problem != null ? null : _save, child: const Text('Save')),
          const SizedBox(height: 14),
          const Text('Members see your registered name and Earth Card ID when points move, '
              'so nobody can pretend to be someone else.'),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: AppColors.pale, borderRadius: BorderRadius.circular(14)),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: AppColors.mute),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Registered name'),
                Text(registered, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const Text(registeredNameNote),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

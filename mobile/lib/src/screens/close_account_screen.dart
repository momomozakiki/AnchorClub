import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../format.dart';
import '../widgets.dart';
import 'chat_parts.dart' show askFirst;
import 'update_screen.dart';

/// Asking for the account to be deleted (database step 032). Asking deletes nothing: the club does it after 7 days, and until then the
/// member can take it back. The website has the same page for somebody without the app: [page].
class CloseAccountScreen extends StatefulWidget {
  const CloseAccountScreen({super.key, required this.page});

  final Uri page;

  @override
  State<CloseAccountScreen> createState() => _CloseAccountScreenState();
}

class _CloseAccountScreenState extends State<CloseAccountScreen> {
  final _note = TextEditingController();
  AccountClosing? _mine;
  String? _problem;
  bool _busy = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_mine == null && _problem == null) _run((c) => c.accountClosing());
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<bool> _run(Future<AccountClosing> Function(ClubApi c) call) async {
    final club = AppScope.clubOf(context);
    setState(() => _busy = true);
    AccountClosing? now;
    String? problem;
    try {
      now = await call(club);
    } on ClubError catch (e) {
      problem = e.message;
    }
    if (!mounted) return false;
    setState(() {
      _busy = false;
      _mine = now ?? _mine;
      _problem = problem;
    });
    return problem == null;
  }

  Future<void> _ask() async {
    if (!await askFirst(context, title: 'Ask the club to delete your account?', text: 'You have 7 days to change your mind.', yes: 'Ask to delete') || !mounted) return;
    if (await _run((c) => c.askAccountClosing(_note.text)) && mounted) showMessage(context, 'The club has your request.');
  }

  Future<void> _stop() async {
    if (await _run((c) => c.stopAccountClosing()) && mounted) showMessage(context, 'Your account stays.');
  }

  @override
  Widget build(BuildContext context) {
    final m = _mine, asked = m?.asked, points = m?.points ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Delete my account')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        const SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Nothing is deleted yet when you ask. For 7 days you can take it back. Then the club deletes your account, within 30 days.'),
            SizedBox(height: 10),
            Text('What goes: your login, name, email, phone, nationality, Earth Card, companies you listed, and your place in every chat.'),
            SizedBox(height: 10),
            Text('What stays: the record of points that moved and of deals, because other members and the club\'s books need it. '
                'Chats are only on phones: remove this app to remove yours. What you wrote stays with the people you wrote to.'),
          ]),
        ),
        if (_problem case final problem?) NoticeCard(problem, textKey: const Key('close-problem'), icon: Icons.error_outline),
        if (_busy && m == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (m == null && !_busy || m != null && !m.on && asked == null)
          SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('You can also ask on our website, or ask the club directly.'),
              const SizedBox(height: 10),
              OutlinedButton(key: const Key('close-site'), onPressed: () => openSite(context, widget.page), child: const Text('Open the page')),
            ]),
          ),
        if (asked != null && m != null)
          SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('You asked on ${formatDate(asked)}. The club can delete your account from ${formatDate(m.from!)}.', key: const Key('close-asked')),
              if (points > 0) ...[const SizedBox(height: 10), Text('You still have ${formatPoints(points)} points. Use them, or the club asks you about them.')],
              const SizedBox(height: 12),
              OutlinedButton(key: const Key('close-stop'), onPressed: _busy ? null : _stop, child: const Text('Keep my account')),
            ]),
          )
        else if (m != null && m.staff)
          const SoftCard(child: Text('You are on the club\'s staff. Ask a Super Admin to take your role away first.', key: Key('close-staff')))
        else if (m != null && m.on)
          SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (points > 0) ...[Text('You still have ${formatPoints(points)} points.', style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 10)],
              TextField(key: const Key('close-note'), controller: _note, maxLength: 300, minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'Anything we should know? (optional)')),
              const SizedBox(height: 10),
              FilledButton(key: const Key('close-ask'), onPressed: _busy ? null : _ask, child: const Text('Ask to delete my account')),
            ]),
          ),
      ]),
    );
  }
}

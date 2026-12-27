import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/adts.dart';
import '../chat/chat_api.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/chat_words.dart';
import '../chat/file_kinds.dart';
import '../format.dart';
import '../server_message.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_file_screens.dart';
import 'chat_parts.dart';
import 'chat_voice_parts.dart';

/// A member reports a message (docs/chat.md, F6): why, a few words if they like, and what is sent along.
class ChatReportForm extends StatefulWidget {
  const ChatReportForm(this.message, {super.key});

  final String message;

  @override
  State<ChatReportForm> createState() => _ChatReportFormState();
}

class _ChatReportFormState extends State<ChatReportForm> {
  final _note = TextEditingController();

  /// Made once, so that a second try after a lost answer is one report.
  final _id = ChatStore.newId();
  String? _reason;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send(ChatHub hub) async {
    if (_reason == null) return showMessage(context, 'Pick a reason.');
    final items = hub.store!.evidence(widget.message), m = hub.store!.message(widget.message);
    if (items == null || m == null) return showMessage(context, 'The words of this message are gone.');
    setState(() => _busy = true);
    final ok = await tell(
        context, hub.sync!.act('chat_report', {'id': _id, 'chat': m.chat, 'message': m.id, 'reason': _reason, 'note': _note.text, 'items': items}),
        done: 'Thank you. The club looks at it.');
    if (ok && m.isFile) {
      final problem = await hub.sync!.files.report(_id, m.id);
      if (problem != null && mounted) showMessage(context, 'Your report went out, without the file. $problem');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ChatGuard(builder: (context, hub) {
        final m = hub.store!.message(widget.message), p = m?.sender == null ? null : hub.store!.person(m!.sender!);
        final around = (hub.store!.evidence(widget.message)?.length ?? 1) - 1;
        return Scaffold(
          appBar: AppBar(title: const Text('Report a message')),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            SoftCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p?.name ?? 'Former member', style: const TextStyle(fontWeight: FontWeight.w800)),
                if (m?.isFile == true) Text(fileLine(m!), style: const TextStyle(fontWeight: FontWeight.w700)),
                if ((m?.words ?? '').isNotEmpty) Text(m!.words!),
              ]),
            ),
            Text(
                'This message${around == 0 ? '' : ' and $around around it'} go${around == 0 ? 'es' : ''} to '
                '${p?.staff == true ? 'a Super Admin only, because it is about staff' : 'the staff'}. ${p?.name ?? 'The person'} isn\'t told who reported.'
                '${m?.isFile != true ? '' : hub.store!.file(m!.id)?.here == true ? ' The file goes along.' : ' The file isn\'t on this phone, so it doesn\'t go along.'}'),
            const CardHeading('Why?'),
            SoftCard.list(
              child: RadioGroup<String>(
                groupValue: _reason,
                onChanged: (v) => setState(() => _reason = v),
                child: Column(children: [
                  for (final r in reportReasons.entries) RadioListTile(key: Key('reason-${r.key}'), value: r.key, title: Text(r.value), contentPadding: EdgeInsets.zero),
                ]),
              ),
            ),
            TextField(key: const Key('report-note'), controller: _note, maxLength: 300, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Anything to add? (optional)')),
          ]),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.all(16),
            child: FilledButton(key: const Key('report-send'), onPressed: _busy ? null : () => _send(hub), child: const Text('Send report')),
          ),
        );
      });
}

String _moment(int at) {
  final t = DateTime.fromMillisecondsSinceEpoch(at);
  return '${formatDay(t)} ${formatTime(t)}';
}

/// Asks the server once when it opens, and again on Try again.
mixin _Ask<T extends StatefulWidget> on State<T> {
  Map<String, dynamic>? answer;
  String? problem;
  bool _asked = false;

  (String, Map<String, dynamic>) get question;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    ask();
  }

  Future<void> ask() async {
    final hub = AppScope.chatOf(context);
    final (fn, args) = question;
    Map<String, dynamic>? r;
    String? p;
    try {
      r = await hub.api.call(fn, args);
      if (r['ok'] != true) p = '${r['message']}';
    } on ChatOffline {
      p = noConnection;
    }
    if (!mounted) return;
    setState(() {
      problem = p;
      if (p == null) answer = r;
    });
  }

  Widget waiting() => problem == null
      ? const Center(child: CircularProgressIndicator())
      : ListView(padding: const EdgeInsets.all(16), children: [NoticeCard(problem!, icon: Icons.cloud_off_outlined, action: 'Try again', onAction: ask)]);
}

/// The Report tab of chat, for staff: the open reports they may handle, the oldest first.
class ChatReportsTab extends StatefulWidget {
  const ChatReportsTab({super.key});

  @override
  State<ChatReportsTab> createState() => _ChatReportsTabState();
}

class _ChatReportsTabState extends State<ChatReportsTab> with _Ask {
  @override
  (String, Map<String, dynamic>) get question => ('chat_reports_list', const {});

  @override
  Widget build(BuildContext context) => ChatTab(
        title: 'Reports',
        builder: (context, hub) => TabList(children: [
          const TabTitle('Reports'),
          if (answer == null)
            problem == null
                ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                : NoticeCard(problem!, icon: Icons.cloud_off_outlined, action: 'Try again', onAction: ask)
          else ...[
            if ((answer!['reports'] as List).isEmpty)
              const SoftCard(child: Text('No open reports.', textAlign: TextAlign.center))
            else
              SoftCard.list(
                child: Column(
                  children: withLines([
                    for (final r in (answer!['reports'] as List).cast<Map<String, dynamic>>())
                      MenuRow(
                          key: Key('report-${r['id']}'),
                          icon: Icons.flag_outlined,
                          title: reportReasons[r['reason']] ?? 'Report',
                          subtitle: '${r['shown']} in ${r['chat']}, ${chatWhen(r['at'] as int)}${r['late'] == true ? '. Open for more than 14 days' : ''}',
                          onTap: () async {
                            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatReportScreen(r['id'] as String)));
                            if (mounted) await ask();
                          }),
                  ]),
                ),
              ),
            const Text('Closed reports, the log and all groups are on the website, under Chat.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.mute)),
          ],
        ]),
      );
}

/// Staff: one report, with the words, and what can be done.
class ChatReportScreen extends StatefulWidget {
  const ChatReportScreen(this.id, {super.key});

  final String id;

  @override
  State<ChatReportScreen> createState() => _ChatReportScreenState();
}

class _ChatReportScreenState extends State<ChatReportScreen> with _Ask {
  @override
  (String, Map<String, dynamic>) get question => ('chat_report_open', {'id': widget.id});
  String? _reporter;

  /// The reported voice message. It plays only here and isn't kept.
  File? _voice;

  @override
  void dispose() {
    final f = _voice;
    if (f != null) {
      unawaited(_hub?.player.stop());
      if (f.existsSync()) f.deleteSync();
    }
    super.dispose();
  }

  ChatHub? _hub;
  bool get _isVoice => ((answer?['items'] as List?) ?? const []).any((i) => i is Map && i['id'] == answer!['message'] && i['kind'] == 'voice');

  Future<void> _name(ChatHub hub) async {
    if (!await askFirst(context, title: 'See who reported?', text: 'It is noted that you looked.', yes: 'Show name', red: false) || !mounted) return;
    try {
      final r = await hub.api.call('chat_report_name', {'id': widget.id});
      if (!mounted) return;
      r['ok'] == true ? setState(() => _reporter = '${r['name']} (Earth Card ID No. ${formatMemberNo(r['card'] as num?)})') : showMessage(context, '${r['message']}');
    } on ChatOffline {
      if (mounted) showMessage(context, noConnection);
    }
  }

  /// The club's copy, only for this report. It is shown and not kept.
  Future<void> _show(ChatHub hub) async {
    final r = await hub.sync!.files.reported(widget.id);
    if (!mounted) return;
    final bytes = r.bytes, type = bytes == null ? null : typeOf(bytes);
    if (type == null) return showMessage(context, r.problem ?? 'This kind of file can\'t be shown.');
    if (type.startsWith('audio/')) {
      _hub = hub;
      setState(() => _voice = hub.store!.aside(type, bytes!));
    } else if (type.startsWith('image/')) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatPictureScreen('Reported photo', bytes!)));
    } else {
      await tell(context, hub.phoneFiles.show(hub.store!.aside(type, bytes!), type));
    }
  }

  Future<void> _close(ChatHub hub) async {
    final words = await showDialog<String>(context: context, builder: (_) => _CloseDialog(voice: _isVoice));
    if (words == null || !mounted) return;
    if (await tell(context, hub.sync!.act('chat_report_close', {'id': widget.id, 'outcome': words}), done: 'Report closed.') && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ChatGuard(builder: (context, hub) {
        final r = answer;
        final stopped = r?['stopped'] as Map?;
        return Scaffold(
          appBar: AppBar(title: const Text('Report')),
          body: r == null
              ? waiting()
              : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                  SoftCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(reportReasons[r['reason']] ?? 'Report', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      Text('${r['chat']}, ${_moment(r['at'] as int)}', style: const TextStyle(color: AppColors.mute)),
                      if (r['note'] != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('"${r['note']}"')),
                      const SizedBox(height: 8),
                      Text('About: ${r['shown']}${r['registered'] == null || r['registered'] == r['shown'] ? '' : ', registered as ${r['registered']}'}'
                          '${r['card'] == null ? '' : ', Earth Card ID No. ${formatMemberNo(r['card'] as num)}'}'),
                      if (stopped != null)
                        Text(stopped['until'] == null
                            ? 'Stopped from writing until staff lift it.'
                            : 'Stopped from writing until ${formatDate(DateTime.fromMillisecondsSinceEpoch(stopped['until'] as int))}.'),
                      Text(_reporter == null ? 'Reported by a member.' : 'Reported by $_reporter. It is noted that you looked.', key: const Key('reporter')),
                      if (r['may_name'] == true && _reporter == null) TextButton(key: const Key('report-name'), onPressed: () => _name(hub), child: const Text('Show who reported')),
                    ]),
                  ),
                  const CardHeading('The message and what was around it'),
                  if (r['items'] == null) const NoticeCard('The words are gone. They are kept for 90 days after a report is closed.'),
                  for (final i in ((r['items'] as List?) ?? const []).cast<Map<String, dynamic>>()) _item(i, r['message'] == i['id'], r['gone'] == true),
                  const SizedBox(height: 8),
                  if (r['gone'] != true)
                    FilledButton(
                        key: const Key('report-remove'),
                        style: FilledButton.styleFrom(backgroundColor: AppColors.red),
                        onPressed: () async {
                          if (await askFirst(context, title: 'Remove this message?', text: 'It goes from the chat on every phone, the next time each phone connects.', yes: 'Remove message') &&
                              context.mounted &&
                              await tell(context, hub.sync!.act('chat_message_remove', {'id': r['message']}), done: 'Message removed.')) {
                            await ask();
                          }
                        },
                        child: const Text('Remove message')),
                  if (((r['items'] as List?) ?? const []).any((i) => i is Map && i['id'] == r['message'] && fileKinds.contains(i['kind'])))
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: OutlinedButton(
                          key: const Key('report-file-remove'),
                          style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
                          onPressed: () => removeFile(context, hub, r['message'] as String),
                          child: const Text('Remove this file everywhere')),
                    ),
                  const SizedBox(height: 10),
                  if (r['person'] != null && stopped == null)
                    OutlinedButton(
                        key: const Key('report-stop'),
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
                        onPressed: () async => await stopPerson(context, hub, r['person'] as String, '${r['shown']}') ? ask() : null,
                        child: const Text('Stop this person from writing')),
                  const SizedBox(height: 10),
                  if (r['closed'] == null) OutlinedButton(key: const Key('report-close'), onPressed: () => _close(hub), child: const Text('Close report')),
                ]),
        );
      });

  Widget _item(Map<String, dynamic> i, bool it, bool gone) => SoftCard(
        margin: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (it) Padding(padding: const EdgeInsets.only(bottom: 6), child: Tag(gone ? 'Reported message, removed' : 'Reported message', icon: Icons.flag)),
          Text('${i['shown']}, ${_moment(i['at'] as int)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          if (fileKinds.contains(i['kind'])) ...[
            Text(i['kind'] == 'voice' ? 'Voice message' : '${i['type']}'.startsWith('image/') ? 'Photo' : saveName(i['name'] as String?, '${i['type']}'), style: const TextStyle(fontWeight: FontWeight.w700)),
            if (it && _voice != null)
              VoiceRow(AppScope.chatOf(context), 'report-${widget.id}', _voice!, soundOf(_voice!.readAsBytesSync()).length, ink: AppColors.navy)
            else if (it)
              TextButton.icon(key: const Key('report-file'), icon: Icon(i['kind'] == 'voice' ? Icons.play_arrow : Icons.visibility_outlined), label: Text(i['kind'] == 'voice' ? 'Listen to it' : 'Show the file'), onPressed: () => _show(AppScope.chatOf(context))),
          ],
          if ('${i['body'] ?? ''}'.isNotEmpty) Text('${i['body']}'),
          if (i['first'] is String)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Before it was edited: ${i['first']}', style: const TextStyle(fontStyle: FontStyle.italic))),
          const SizedBox(height: 4),
          Text(switch (i['match']) { true => 'These are the words that were sent.', false => 'NOT the words that were sent.', _ => 'It can\'t be checked whether these words were sent.' },
              style: TextStyle(fontSize: 12, fontWeight: i['match'] == true ? FontWeight.w400 : FontWeight.w700, color: i['match'] == true ? AppColors.mute : AppColors.red)),
        ]),
      );
}

class _CloseDialog extends StatefulWidget {
  const _CloseDialog({this.voice = false});

  /// Nobody can read a voice message, so the report says in words what was heard.
  final bool voice;

  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  final _words = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Close this report?'),
        content: TextField(
            key: const Key('close-words'),
            controller: _words,
            maxLength: 200,
            autofocus: true,
            decoration: InputDecoration(labelText: widget.voice ? 'What was heard, and what was done?' : 'What was done?', hintText: widget.voice ? 'For example: shouting. Talked to them' : 'For example: talked to them')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: const Key('close-yes'), onPressed: () => Navigator.pop(context, _words.text), child: const Text('Close report')),
        ],
      );
}

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/chat_api.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/chat_sync.dart';
import '../chat/chat_words.dart';
import '../format.dart';
import '../news_links.dart';
import '../server_message.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_file_screens.dart';
import 'chat_info_screen.dart';
import 'chat_parts.dart';
import 'chat_report_screen.dart';
import 'chat_rules_screen.dart';
import 'chat_voice_parts.dart';

/// One group: the messages, newest at the bottom, and the box to write in. Everything comes from the phone, so it opens at once.
class ChatScreen extends StatefulWidget {
  const ChatScreen(this.chat, {super.key, this.open = openInBrowser});

  final String chat;
  final OpenLink open;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const _page = 50;
  static const _fileStays = 'The file itself stays in My files on each phone that has it.';
  final _scroll = ScrollController();
  final _text = TextEditingController();
  final _focus = FocusNode();
  ChatHub? _hub;
  int _limit = _page;
  bool _full = false;
  String? _replyTo;

  /// The message whose words are being changed, with the id and the secret part of this edit, and what stood in the box before.
  ({String message, String id, String salt, String before})? _editing;
  bool _saving = false;

  /// People picked after an @. Only those whose name still stands in the words go along.
  final _named = <String, ChatPerson>{};

  /// What had been read when the chat was opened, and what there was then: the line "Unread messages" stands between them.
  int _readBefore = 0, _lastBefore = 0;

  /// While the member reads further up, newer messages wait below, so that nothing jumps under their eyes.
  double? _heldAt;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scrolled);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hub != null) return;
    final hub = _hub = AppScope.chatOf(context);
    hub.showing.add(widget.chat);
    final g = hub.store?.group(widget.chat);
    _readBefore = g?.readNo ?? 0;
    _lastBefore = g?.lastNo ?? 0;
    _text.text = hub.drafts[widget.chat] ?? '';
    hub.addListener(_read);
    hub.recorder.addListener(_heard);
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  @override
  void dispose() {
    _hub?.showing.remove(widget.chat);
    _hub?.removeListener(_read);
    _hub?.recorder.removeListener(_heard);
    if (_hub?.recorder.chat == widget.chat) _hub!.recorder.stop();
    _scroll.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Read is what stood on the screen: not while the chats are locked, and not while the member is further up.
  void _read() {
    final hub = _hub!, g = hub.store?.group(widget.chat);
    if (!mounted || hub.locked || _heldAt != null || g == null || !g.isIn || g.lastNo <= g.readNo) return;
    hub.sync!.read(widget.chat);
  }

  void _scrolled() {
    final p = _scroll.position;
    if (p.extentAfter < 600 && !_full) setState(() => _limit += _page);
    final up = p.pixels > 80;
    if (up == (_heldAt != null)) return;
    setState(() => _heldAt = up ? _newest() : null);
    if (!up) _read();
  }

  double _newest() => _hub!.store!.messages(widget.chat, limit: 100).where((m) => m.no != null).lastOrNull?.pos ?? 0;

  void _toEnd() {
    setState(() => _heldAt = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _read();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    if (text.runes.length > 2000) return showMessage(context, 'This message is too long (2,000 characters at most).');
    _hub!.sync!.send(widget.chat, text, replyTo: _replyTo, mentions: [for (final p in _named.values) if (text.contains('@${p.name}')) p].take(10).toList());
    _named.clear();
    _hub!.drafts.remove(widget.chat);
    _text.clear();
    _replyTo = null;
    _readBefore = _hub!.store!.group(widget.chat)!.lastNo; // whoever answers has seen the line
    _toEnd();
  }

  void _edit(ChatMessage m) {
    setState(() {
      _editing = (message: m.id, id: ChatStore.newId(), salt: ChatStore.newSalt(), before: _editing?.before ?? _text.text);
      _replyTo = null;
      _text.text = m.body ?? '';
    });
    _focus.requestFocus();
  }

  void _endEdit() => setState(() {
        _text.text = _editing!.before;
        _editing = null;
      });

  Future<void> _saveEdit(ChatHub hub) async {
    final e = _editing!, text = _text.text.trim();
    if (_saving || text.isEmpty) return;
    if (text.runes.length > 2000) return showMessage(context, 'This message is too long (2,000 characters at most).');
    if (text == hub.store!.message(e.message)?.body) return _endEdit();
    setState(() => _saving = true);
    // The words stay in the box when it didn't work.
    final ok = await tell(context, hub.sync!.edit(e.message, text, id: e.id, salt: e.salt));
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok && _editing?.id == e.id) _endEdit();
  }

  /// "@ma" just before the cursor: the people of this group whose name begins like that.
  List<ChatPerson> _askedFor(ChatHub hub) {
    final v = _text.value, at = v.selection.isValid && v.selection.isCollapsed ? v.selection.end : v.text.length;
    final m = RegExp(r'(?:^|\s)@([^@\n]{0,40})$').firstMatch(v.text.substring(0, at));
    if (m == null) return const [];
    final typed = m[1]!.toLowerCase();
    bool fits(ChatPerson p) => p.name.toLowerCase().split(' ').any((w) => w.startsWith(typed)) || p.name.toLowerCase().startsWith(typed);
    return hub.store!.people(widget.chat).where((p) => p.id != hub.me && !p.former && fits(p)).take(4).toList();
  }

  void _name(ChatPerson p) {
    final v = _text.value, at = v.selection.isValid ? v.selection.end : v.text.length;
    final start = v.text.lastIndexOf('@', at - 1);
    if (start < 0) return;
    final words = '${v.text.substring(0, start)}@${p.name} ';
    _named[p.id] = p;
    _text.value = TextEditingValue(text: words + v.text.substring(at), selection: TextSelection.collapsed(offset: words.length));
    _hub!.drafts[widget.chat] = _text.text;
  }

  /// The recording started or stopped, or has something to say.
  bool _recording = false;
  void _heard() {
    if (!mounted) return;
    final r = _hub!.recorder, on = r.chat == widget.chat;
    if (on != _recording) setState(() => _recording = on);
    if (on) return;
    if (r.takeNote() case final note?) showMessage(context, note);
  }

  Future<void> _record(ChatHub hub) async {
    await hub.player.pause();
    if (mounted) await tell(context, hub.recorder.start(() => hub.store, widget.chat));
  }

  Future<void> _sendVoice(ChatHub hub) async {
    final draft = _recording ? await hub.recorder.stop() : hub.store?.draft(widget.chat);
    if (draft == null || hub.sync == null) return;
    hub.recorder.takeNote();
    await hub.player.stop();
    try {
      hub.sync!.sendDraft(draft.id, replyTo: _replyTo);
    } on FileSystemException {
      if (mounted) showMessage(context, 'This phone is full. Make some room, and try again.');
      return;
    }
    if (!mounted) return;
    _replyTo = null;
    _readBefore = hub.store!.group(widget.chat)!.lastNo;
    _toEnd();
  }

  bool _picking = false;

  Future<void> _attach(ChatHub hub) async {
    if (_picking) return;
    _picking = true;
    try {
      // What was typed already goes with it, as its words.
      if (!await sendFile(context, hub, widget.chat, caption: _text.text.trim(), replyTo: _replyTo) || !mounted) return;
      hub.drafts.remove(widget.chat);
      _text.clear();
      _replyTo = null;
      _readBefore = hub.store!.group(widget.chat)!.lastNo;
      _toEnd();
    } finally {
      _picking = false;
    }
  }

  void _go(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  Future<void> _menu(ChatHub hub, ChatMessage m, bool canWrite) async {
    final mine = m.sender == hub.me, sent = m.no != null, text = m.kind == 'text' || m.isFile && (m.body ?? '').isNotEmpty;
    final young = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(m.at)) < const Duration(days: 365);
    final words = text && !hub.isBlocked(m.sender);
    final group = hub.store!.group(widget.chat)!, pinned = hub.store!.pinned(widget.chat)?.id == m.id;
    // The server decides; here it only keeps the menu short.
    final fresh = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(m.at)) < const Duration(minutes: 15);
    final runs = hub.rights.openGroups && group.isIn && group.isGroup && canWrite && sent && m.goneBy == null && m.kind == 'text';
    final file = m.goneBy != null || hub.isBlocked(m.sender) ? null : hub.store!.file(m.id);
    final what = await askWhat(context, mine ? 'Your message' : 'Message from ${hub.nameOf(m.sender)}', [
      if (sent && canWrite && (words || file != null)) (key: 'reply', icon: Icons.reply, label: 'Reply'),
      if (mine && sent && canWrite && fresh && hub.editOn && m.goneBy == null && m.kind == 'text') (key: 'edit', icon: Icons.edit_outlined, label: 'Edit'),
      if (words) (key: 'copy', icon: Icons.copy, label: 'Copy'),
      if (runs && !pinned && hub.pinOn && words) (key: 'pin', icon: Icons.push_pin_outlined, label: 'Pin on top of the group'),
      if (runs && pinned) (key: 'unpin', icon: Icons.push_pin, label: 'Take the pin away'),
      if (file != null && file.here && (m.isVoice ? hub.voiceOn : hub.filesOn)) (key: 'on', icon: Icons.forward_outlined, label: 'Send on'),
      if (file != null && file.here) (key: 'share', icon: Icons.share_outlined, label: 'Save or share'),
      if (mine && sent) (key: 'seen', icon: Icons.done_all, label: 'Who has read it'),
      if (!sent && m.state != 'waiting') (key: 'again', icon: Icons.refresh, label: 'Try again'),
      if (mine && sent && young) (key: 'all', icon: Icons.delete_outline, label: 'Delete for everyone'),
      (key: 'me', icon: Icons.delete_outline, label: sent ? 'Delete for me' : 'Do not send'),
      if (!mine && sent && m.words != null) (key: 'report', icon: Icons.flag_outlined, label: 'Report'),
      if (!mine && sent && young && hub.rights.moderate) (key: 'staff', icon: Icons.delete_sweep_outlined, label: 'Remove for everyone, as staff'),
      if (sent && file != null && file.state != 'removed' && hub.rights.moderate) (key: 'file', icon: Icons.hide_image_outlined, label: 'Remove this file everywhere, as staff'),
    ]);
    if (what == null || !mounted) return;
    switch (what) {
      case 'reply':
        if (_editing != null) _endEdit();
        setState(() => _replyTo = m.id);
        _focus.requestFocus();
      case 'edit':
        _edit(m);
      case 'pin':
        await tell(context, hub.sync!.pin(widget.chat, m.id), done: 'Pinned.');
      case 'unpin':
        await tell(context, hub.sync!.unpin(widget.chat), done: 'Not pinned any more.');
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.body ?? ''));
        if (mounted) showMessage(context, 'Copied.');
      case 'on':
        _go(ChatSendOnScreen(m.id));
      case 'share':
        await shareChatFile(context, hub, file!.file, file.type, file.name);
      case 'file':
        await removeFile(context, hub, m.id);
      case 'seen':
        await _seen(hub, m);
      case 'again':
        hub.sync!.again(m.id);
      case 'me':
        if (!sent || await askFirst(context, title: 'Delete for me?', text: 'It goes from this chat on this phone only. Others still have it.${file == null ? '' : ' $_fileStays'}', yes: 'Delete for me')) {
          hub.sync!.hide(m.id);
        }
      case 'all':
        if (await askFirst(context,
                title: 'Delete for everyone?', text: 'The message goes from this chat on every phone, the next time each phone connects.${file == null ? '' : ' $_fileStays'}', yes: 'Delete for everyone') &&
            mounted) {
          await tell(context, hub.sync!.deleteForAll(m.id), done: 'Deleted for everyone.');
        }
      case 'report':
        _go(ChatReportForm(m.id));
      case 'staff':
        if (await askFirst(context,
                title: 'Remove this message?', text: 'It goes from the chat on every phone, the next time each phone connects. The group sees "Message removed by staff". It is noted who did it.', yes: 'Remove message') &&
            mounted) {
          await tell(context, hub.sync!.act('chat_message_remove', {'id': m.id}), done: 'Message removed.');
        }
    }
  }

  /// Asked only when the member wants to know (R11).
  Future<void> _seen(ChatHub hub, ChatMessage m) async {
    Map<String, dynamic> r;
    try {
      r = await hub.api.call('chat_seen', {'chat': widget.chat});
    } on ChatOffline {
      r = {'message': noConnection};
    }
    if (!mounted) return;
    if (r['ok'] != true) return showMessage(context, '${r['message']}');
    final read = <String>[], got = <String>[], none = <String>[];
    for (final p in (r['people'] as List).cast<Map<String, dynamic>>()) {
      if ((p['from'] as int) >= m.no!) continue; // joined later
      final name = hub.nameOf(p['id'] as String);
      (p['read'] as int) >= m.no! ? read.add(name) : ((p['got'] as int?) ?? 0) >= m.no! ? got.add(name) : none.add(name);
    }
    Widget part(String title, List<String> names) => names.isEmpty
        ? const SizedBox()
        : Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$title: ${names.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(names.join(', ')),
            ]),
          );
    await askWhat(context, 'Who has read it', const [],
        top: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          part('Read', read),
          part('Received', got),
          part('Not received yet', none),
          if (read.isEmpty && got.isEmpty && none.isEmpty) const Text('Nobody else was in the group then.'),
        ]));
  }

  @override
  Widget build(BuildContext context) => ChatGuard(builder: (context, hub) {
        final store = hub.store!, g = store.group(widget.chat);
        if (g == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
        final all = store.messages(widget.chat, limit: _limit);
        _full = all.length < _limit;
        final held = _heldAt, below = held == null ? 0 : all.where((m) => m.no != null && m.pos > held).length;
        final rows = [for (final m in all.reversed) if (held == null || m.no == null || m.pos <= held) m];
        final whyNot = hub.whyNot(g) ?? (hub.sync!.state == ChatState.shut ? 'Chat isn\'t open to you right now.' : null);
        final size = g.isIn ? g.size : 0;
        final kept = g.isIn ? store.pinned(widget.chat) : null, pin = kept == null || hub.isBlocked(kept.by) ? null : kept;
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: InkWell(
              key: const Key('group-info'),
              onTap: () => _go(ChatInfoScreen(widget.chat)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(children: [
                  ChatPic(g, hub.me, size: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      Text(
                          size == 0
                              ? 'Tap for info'
                              : switch (g.sort) { 'club' when g.withId == hub.me => 'All staff read this, tap for info', 'club' => 'Club chat, tap for info', 'direct' => 'One to one, tap for info', _ => '${peopleCount(size)}, tap for info' },
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: AppColors.mute)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
          body: Column(children: [
            if (pin != null) _pinned(hub, g, pin),
            Expanded(
              child: Stack(children: [
                ListView.builder(
                  key: const Key('messages'),
                  controller: _scroll,
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  itemCount: rows.length,
                  itemBuilder: (context, i) => _line(hub, rows, i, whyNot == null && hub.rules == null),
                ),
                if (held != null)
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: FloatingActionButton.small(
                      key: const Key('to-end'),
                      heroTag: null,
                      tooltip: below > 0 ? '$below new, go to the end' : 'Go to the end',
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.blue,
                      onPressed: _toEnd,
                      child: Badge(isLabelVisible: below > 0, label: Text('$below'), backgroundColor: AppColors.red, child: const Icon(Icons.keyboard_arrow_down)),
                    ),
                  ),
              ]),
            ),
            if (whyNot == null && hub.rules != null)
              Material(
                color: Colors.white,
                child: SafeArea(
                  minimum: const EdgeInsets.all(12),
                  top: false,
                  child: FilledButton(key: const Key('rules-first'), onPressed: () => _go(const ChatRulesScreen()), child: const Text('Read the chat rules to write')),
                ),
              )
            else if (whyNot != null)
              Material(
                color: Colors.white,
                child: SafeArea(
                  top: false,
                  child: Padding(padding: const EdgeInsets.all(16), child: Text(whyNot, key: const Key('cant-write'), textAlign: TextAlign.center)),
                ),
              )
            else
              _composer(hub),
          ]),
        );
      });

  /// The pinned message on top. A tap shows all of it.
  Widget _pinned(ChatHub hub, ChatGroup g, ({String id, String? by, String words, String? salt, int at}) pin) => Material(
        key: const Key('pinned'),
        color: Colors.white,
        child: InkWell(
          onTap: () async {
            final what = await askWhat(context, 'Pinned message', [
              if (hub.rights.openGroups && g.isGroup) (key: 'unpin', icon: Icons.push_pin, label: 'Take the pin away'),
            ],
                top: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${hub.nameOf(pin.by)}, ${formatDay(DateTime.fromMillisecondsSinceEpoch(pin.at))}', style: const TextStyle(fontSize: 13, color: AppColors.mute)),
                  const SizedBox(height: 6),
                  LinkText(pin.words, open: widget.open),
                ]));
            if (what == 'unpin' && mounted) await tell(context, hub.sync!.unpin(widget.chat), done: 'Not pinned any more.');
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
            child: Row(children: [
              const Icon(Icons.push_pin, size: 18, color: AppColors.blue, semanticLabel: 'Pinned message'),
              const SizedBox(width: 10),
              Expanded(child: Text(pin.words.replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
            ]),
          ),
        ),
      );

  /// A message with what stands above it: the day, and the line before the first unread one.
  Widget _line(ChatHub hub, List<ChatMessage> rows, int i, bool canWrite) {
    final m = rows[i], older = i + 1 < rows.length ? rows[i + 1] : null;
    DateTime day(ChatMessage m) => DateUtils.dateOnly(DateTime.fromMillisecondsSinceEpoch(m.at));
    bool isNew(ChatMessage m) => m.no != null && m.no! > _readBefore && m.no! <= _lastBefore && m.sender != hub.me && m.kind != 'system';
    final newDay = older == null || day(older) != day(m);
    final firstNew = _readBefore > 0 && isNew(m) && !rows.skip(i + 1).takeWhile((x) => x.no == null || x.no! > _readBefore).any(isNew);
    return Column(key: ValueKey(m.id), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (newDay) _middle(formatDay(day(m)), bold: true),
      if (firstNew)
        const Padding(
          key: Key('unread-line'),
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Expanded(child: Divider(color: AppColors.blue)),
            Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('Unread messages', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.blue))),
            Expanded(child: Divider(color: AppColors.blue)),
          ]),
        ),
      if (m.kind == 'system')
        _middle(hub.lineOf(m))
      else if (m.kind == 'gap')
        Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.mute), borderRadius: BorderRadius.circular(12)),
          child: const Text(missingWords, textAlign: TextAlign.center, style: TextStyle(fontSize: 13)),
        )
      else
        _Bubble(
          hub: hub,
          message: m,
          // One name above several messages in a row from the same person.
          named: newDay || firstNew || older.sender != m.sender || older.kind == 'system' || older.kind == 'gap',
          open: widget.open,
          onMenu: m.goneBy != null && m.no == null ? null : () => _menu(hub, m, canWrite),
          onPerson: m.sender == null ? null : () => showPerson(context, hub, m.sender!, group: hub.store!.group(widget.chat)),
        ),
    ]);
  }

  Widget _middle(String text, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: AppColors.mute)),
      );

  Widget _composer(ChatHub hub) {
    final re = _replyTo == null ? null : hub.store!.message(_replyTo!);
    final draft = _recording ? null : hub.store!.draft(widget.chat);
    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(hub.filesOn ? 4 : 12, 8, 8, 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_editing != null)
              Row(children: [
                Expanded(child: _Quote(title: 'Editing your message', text: 'Everybody sees that it was edited.')),
                IconButton(key: const Key('edit-stop'), tooltip: 'Stop editing', icon: const Icon(Icons.close), onPressed: _saving ? null : _endEdit),
              ])
            else if (hub.mentionOn)
              ListenableBuilder(
                listenable: _text,
                builder: (context, _) {
                  final people = _askedFor(hub);
                  if (people.isEmpty) return const SizedBox();
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Wrap(spacing: 8, children: [
                        for (final p in people)
                          ActionChip(
                              key: Key('name-${p.id}'), materialTapTargetSize: MaterialTapTargetSize.padded, avatar: ExcludeSemantics(child: PersonCoin(p, size: 22)), label: Text(p.name), onPressed: () => _name(p)),
                      ]),
                    ),
                  );
                },
              ),
            if (re != null)
              Row(children: [
                Expanded(child: _Quote(title: 'Replying to ${re.sender == hub.me ? 'yourself' : hub.nameOf(re.sender)}', text: hub.lineOf(re))),
                IconButton(tooltip: 'Stop replying', icon: const Icon(Icons.close), onPressed: () => setState(() => _replyTo = null)),
              ]),
            if (_recording)
              RecordingBar(hub.recorder, onSend: () => _sendVoice(hub))
            else if (draft != null)
              DraftBar(hub, draft, onSend: () => _sendVoice(hub))
            else
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (hub.filesOn && _editing == null) IconButton(key: const Key('attach'), tooltip: 'Send a photo or a document', icon: const Icon(Icons.attach_file, color: AppColors.mute), onPressed: () => _attach(hub)),
              Expanded(
                child: TextField(
                  key: const Key('message'),
                  controller: _text,
                  focusNode: _focus,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: 'Message',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: AppColors.line)),
                  ),
                  onChanged: (t) => _editing == null ? hub.drafts[widget.chat] = t : null,
                ),
              ),
              const SizedBox(width: 4),
              ListenableBuilder(
                listenable: _text,
                builder: (context, _) => _editing != null
                    ? IconButton.filled(key: const Key('edit-save'), tooltip: 'Save', icon: const Icon(Icons.check), onPressed: _saving || _text.text.trim().isEmpty ? null : () => _saveEdit(hub))
                    : hub.voiceOn && _text.text.trim().isEmpty
                    ? IconButton.filled(key: const Key('record'), tooltip: 'Record a voice message', icon: const Icon(Icons.mic), onPressed: () => _record(hub))
                    : IconButton.filled(key: const Key('send-message'), tooltip: 'Send', icon: const Icon(Icons.send), onPressed: _text.text.trim().isEmpty ? null : _send),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// The message that is answered, in one or two lines.
class _Quote extends StatelessWidget {
  const _Quote({required this.title, required this.text, this.dark = false});

  final String title, text;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        decoration: BoxDecoration(
          color: dark ? AppColors.skyTop : AppColors.page,
          border: Border(left: BorderSide(color: dark ? Colors.white : AppColors.blue, width: 3)),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(fontSize: 12, color: dark ? Colors.white : AppColors.navy),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.hub, required this.message, required this.named, required this.open, this.onMenu, this.onPerson});

  final ChatHub hub;
  final ChatMessage message;
  final bool named;
  final OpenLink open;
  final VoidCallback? onMenu, onPerson;

  @override
  Widget build(BuildContext context) {
    final m = message, mine = m.sender == hub.me, person = m.sender == null ? null : hub.store!.person(m.sender!);
    final ink = mine ? Colors.white : AppColors.navy;
    final plain = m.goneBy != null || m.isUnknown || hub.isBlocked(m.sender);
    final time = formatTime(DateTime.fromMillisecondsSinceEpoch(m.at));
    final re = m.replyTo == null || m.goneBy != null ? null : hub.store!.message(m.replyTo!);
    final bubble = Material(
      color: mine ? AppColors.blue : Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onLongPress: onMenu,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 15, color: ink),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (m.replyTo != null && m.goneBy == null)
                re == null || re.hidden ? _Quote(title: 'Earlier message', text: '', dark: mine) : _Quote(title: hub.nameOf(re.sender), text: hub.lineOf(re), dark: mine),
              if (plain)
                Text(hub.lineOf(m), style: TextStyle(fontStyle: FontStyle.italic, color: ink.withValues(alpha: .8)))
              else ...[
                if (m.isFile) Padding(padding: const EdgeInsets.only(top: 2, bottom: 4), child: ChatFileView(hub, m, ink: ink)),
                if (!m.isFile || (m.body ?? '').isNotEmpty) LinkText(m.body ?? '', open: open, linkColor: mine ? Colors.white : AppColors.blue, names: [for (final p in m.mentions) p.name]),
              ],
              Text(m.edited && m.goneBy == null ? '$time, edited' : time, style: TextStyle(fontSize: 11, color: ink.withValues(alpha: .8))),
            ]),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: named ? 8 : 2),
      child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        if (named && !mine)
          InkWell(
            key: Key('from-${m.id}'),
            onTap: onPerson,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                PersonCoin(person, size: 24),
                const SizedBox(width: 6),
                Flexible(child: Text(hub.nameOf(m.sender), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
                if (person?.staff == true) const Padding(padding: EdgeInsets.only(left: 6), child: Tag('Staff')),
              ]),
            ),
          ),
        Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (mine) _dots(time),
          Flexible(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .76), child: bubble)),
          if (!mine) _dots(time),
        ]),
        if (mine && m.goneBy == null) _state(context),
      ]),
    );
  }

  Widget _dots(String time) => IconButton(
        key: Key('menu-${message.id}'),
        tooltip: 'Actions for message from ${hub.nameOf(message.sender)}, $time',
        icon: const Icon(Icons.more_vert, size: 18, color: AppColors.mute),
        onPressed: onMenu,
      );

  Widget _state(BuildContext context) {
    final m = message;
    Widget line(IconData icon, String text, {Color color = AppColors.mute}) => Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(child: Text(text, style: TextStyle(fontSize: 12, color: color))),
        ]);
    final again = TextButton(key: Key('again-${m.id}'), onPressed: () => hub.sync!.again(m.id), child: Text(m.state == 'old' ? 'Send now' : 'Try again'));
    final not = TextButton(key: Key('not-${m.id}'), onPressed: () => hub.sync!.hide(m.id), child: Text(m.state == 'old' ? 'Do not send' : 'Delete'));
    return switch (m.state) {
      'refused' => Column(crossAxisAlignment: CrossAxisAlignment.end, children: [line(Icons.error_outline, 'Not sent. ${m.why}', color: AppColors.red), Wrap(children: [not, again])]),
      'old' => Column(crossAxisAlignment: CrossAxisAlignment.end, children: [line(Icons.schedule, 'Waiting for more than 24 hours. Send it now?'), Wrap(children: [not, again])]),
      'waiting' => line(Icons.schedule, hub.sync!.files.moving.contains(m.id) ? 'Sending' : 'Waiting'),
      _ => line(Icons.done, 'Sent'),
    };
  }
}

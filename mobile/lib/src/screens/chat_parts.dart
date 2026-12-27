import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/chat_words.dart';
import '../element.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_members_screen.dart';
import 'chat_screen.dart';

/// Pieces that more than one chat screen uses.

/// The round picture of a group: its own, or its first letter on its colour.
class GroupPic extends StatelessWidget {
  const GroupPic(this.name, this.colour, {super.key, this.picture, this.size = 48});

  final String name;
  final int colour;
  final Uint8List? picture;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CircleAvatar(
          radius: size / 2,
          backgroundColor: AppColors.groups[colour.clamp(0, AppColors.groups.length - 1)],
          foregroundImage: picture == null ? null : MemoryImage(picture!),
          onForegroundImageError: picture == null ? null : (_, _) {},
          child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size * .38, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
      );
}

/// The picture of a chat in a list or on top of it.
class ChatPic extends StatelessWidget {
  const ChatPic(this.group, this.me, {super.key, this.size = 48});

  final ChatGroup group;
  final String me;
  final double size;

  @override
  Widget build(BuildContext context) =>
      group.sort == 'club' && group.withId == me ? IconDot(Icons.support_agent, size: size) : GroupPic(group.name, group.colour, picture: group.picture, size: size);
}

/// Opens the chat with the club or with one person, and goes there.
Future<void> openTalk(BuildContext context, ChatHub hub, String function, Map<String, dynamic> args) async {
  final r = await hub.sync!.openChat(function, args);
  if (!context.mounted) return;
  if (r.id == null) return showMessage(context, r.problem!);
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatScreen(r.id!)));
}

/// The member's chat with the club. The first time it says who reads it, before it opens.
Future<void> writeToClub(BuildContext context, ChatHub hub) async {
  final mine = hub.groups.where((g) => g.sort == 'club' && g.withId == hub.me && g.isIn).firstOrNull;
  if (mine != null) {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatScreen(mine.id)));
  } else if (await askFirst(context, title: 'Write to the club?', text: '$clubReads The other members can\'t.', yes: 'Open the chat', red: false) && context.mounted) {
    await openTalk(context, hub, 'chat_club', const {});
  }
}

/// A person's coin, or a plain dot for staff without an element.
class PersonCoin extends StatelessWidget {
  const PersonCoin(this.person, {super.key, this.size = 40});

  final ChatPerson? person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final e = ClubElement.parse(person?.element);
    return e == null ? IconDot(Icons.person_outline, size: size) : ElementCoin(e, size: size);
  }
}

/// The box for a message.
class MessageField extends StatelessWidget {
  const MessageField({super.key, required this.controller, this.focusNode, this.onChanged, this.enabled = true});

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextField(
        key: const Key('message'),
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        minLines: 1,
        maxLines: 5,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: 'Message',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: AppColors.line)),
        ),
        onChanged: onChanged,
      );
}

/// A person in a list: coin, the name they show, Staff mark, and what stands on the right.
class PersonRow extends StatelessWidget {
  const PersonRow(this.person, {super.key, this.you = false, this.note, this.right, this.onTap, this.faded = false});

  final ChatPerson person;
  final bool you;
  final String? note;
  final Widget? right;
  final VoidCallback? onTap;

  /// Somebody who can't be reached.
  final bool faded;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Row(children: [
            Opacity(opacity: faded ? .45 : 1, child: PersonCoin(person)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${person.name}${you ? ' (you)' : ''}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: faded ? AppColors.mute : null)),
                  if (person.staff) const Tag('Staff'),
                ]),
                Text(note ?? 'Earth Card ID No. ${formatMemberNo(person.card)}', style: const TextStyle(fontSize: 12, color: AppColors.mute)),
              ]),
            ),
            ?right,
          ]),
        ),
      );
}

/// Shows its screen only while the chats are open, and draws it again at every change. Chat screens never outlive the chats.
class ChatGuard extends StatelessWidget {
  const ChatGuard({super.key, required this.builder});

  final Widget Function(BuildContext context, ChatHub hub) builder;

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.chatOf(context);
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) => hub.locked
          ? Scaffold(appBar: AppBar(), body: ChatLocked(hub))
          : hub.sync == null
              ? Scaffold(appBar: AppBar(), body: Center(child: Text(hub.problem ?? 'Chat is closed.')))
              : builder(context, hub),
    );
  }
}

/// The same for a tab of chat, which has no page of its own: first what stands in the way of the chats, then the tab.
class ChatTab extends StatelessWidget {
  const ChatTab({super.key, required this.title, required this.builder});

  final String title;
  final Widget Function(BuildContext context, ChatHub hub) builder;

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.chatOf(context);
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        if (hub.problem != null) {
          return TabList(children: [TabTitle(title), NoticeCard(hub.problem!, icon: Icons.warning_amber, action: 'Try again', onAction: hub.start)]);
        }
        if (hub.sync == null) return const Center(child: CircularProgressIndicator());
        if (hub.locked) return ChatLocked(hub);
        if (!hub.understood || hub.lost) return ChatNotice(hub);
        return builder(context, hub);
      },
    );
  }
}

class ChatLocked extends StatefulWidget {
  const ChatLocked(this.hub, {super.key});

  final ChatHub hub;

  @override
  State<ChatLocked> createState() => _ChatLockedState();
}

class _ChatLockedState extends State<ChatLocked> {
  @override
  void initState() {
    super.initState();
    // Asked at once, so that one touch opens the chats.
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? widget.hub.unlock() : null);
  }

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const IconDot(Icons.lock_outline, size: 64),
            const SizedBox(height: 16),
            const Text('Your chats are locked.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(key: const Key('chat-unlock'), onPressed: widget.hub.unlock, child: const Text('Open')),
          ]),
        ),
      );
}

/// Asks before something that can't be taken back by a second tap. True when they said yes.
Future<bool> askFirst(BuildContext context, {required String title, required String text, required String yes, String no = 'Cancel', bool red = true}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
          FilledButton(
              key: const Key('yes'),
              style: red ? FilledButton.styleFrom(backgroundColor: AppColors.red) : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// A list of things to do, from the bottom of the screen. Returns the key of the one that was tapped.
Future<String?> askWhat(BuildContext context, String title, List<({String key, IconData icon, String label})> choices, {Widget? top}) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            CardHeading(title),
            ?top,
            for (final c in choices)
              MenuRow(key: Key('do-${c.key}'), icon: c.icon, title: c.label, onTap: () => Navigator.pop(ctx, c.key)),
          ]),
        ),
      ),
    );

/// A tap on a person: the registered name too (docs/chat.md, D15), so nobody can pose as another member.
Future<void> showPerson(BuildContext context, ChatHub hub, String id, {ChatGroup? group}) async {
  final p = hub.store?.person(id);
  if (p == null) return;
  final inGroup = group != null && hub.store!.people(group.id).any((x) => x.id == id);
  // Whoever runs this open group may take the person out or hand the group over.
  final runs = hub.rights.openGroups && group?.state == 'open' && group!.isGroup, other = id != hub.me && !p.former;
  final what = await askWhat(
    context,
    p.name,
    [
      if (other && hub.mayWriteToOne && group?.sort != 'direct') (key: 'direct', icon: Icons.chat_outlined, label: 'Write to them one to one'),
      if (runs && inGroup && id != hub.me) ...[
        if (p.staff && group.owner != id) (key: 'owner', icon: Icons.manage_accounts_outlined, label: 'Let them run this group'),
        (key: 'remove', icon: Icons.person_remove_outlined, label: 'Remove from this group'),
      ],
      if (other && hub.isBlocked(id))
        (key: 'unblock', icon: Icons.visibility_outlined, label: 'Unblock')
      else if (other && !p.staff)
        (key: 'block', icon: Icons.block, label: 'Block'),
      if (other && hub.rights.moderate) (key: 'stop', icon: Icons.voice_over_off_outlined, label: 'Stop from writing in chat'),
    ],
    top: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PersonCoin(p, size: 56),
        const SizedBox(width: 14),
        Expanded(
          child: p.former
              ? const Text('This account is closed.')
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (p.staff) const Tag('Staff', icon: Icons.verified_outlined),
                  Text('Registered name: ${p.registered ?? p.name}', key: const Key('registered')),
                  Text('Earth Card ID No. ${formatMemberNo(p.card)}'),
                  if (ClubElement.parse(p.element) case final e?) Text('Element: ${e.label}'),
                ]),
        ),
      ]),
    ),
  );
  if (what == null || !context.mounted) return;
  if (what == 'direct') return talkTo(context, hub, p);
  if (what == 'stop') {
    await stopPerson(context, hub, id, p.name);
    return;
  }
  if (what == 'block' || what == 'unblock') {
    if (what == 'block' &&
        !await askFirst(context, title: 'Block ${p.name}?', text: 'You no longer see their messages, on any of your phones. They aren\'t told. You can unblock them in chat, under Settings.', yes: 'Block')) {
      return;
    }
    if (context.mounted) await tell(context, hub.sync!.act('chat_block', {'person': id, 'hide': what == 'block'}), done: what == 'block' ? 'Blocked.' : 'Unblocked.');
    return;
  }
  if (group == null) return;
  if (what == 'remove' &&
      !await askFirst(context, title: 'Remove ${p.name}?', text: 'Nothing new reaches them. What their phone already has stays there.', yes: 'Remove person')) {
    return;
  }
  if (!context.mounted) return;
  await tell(context, hub.sync!.act(what == 'remove' ? 'chat_remove' : 'chat_hand_over', {'chat': group.id, 'person': id}),
      done: what == 'remove' ? '${p.name} removed.' : '${p.name} runs this group now.');
}

/// Staff stop somebody from writing anywhere in chat: for how long, and why.
Future<bool> stopPerson(BuildContext context, ChatHub hub, String id, String name) async {
  final how = await showDialog<({int? days, String reason})>(context: context, builder: (_) => _StopDialog(name));
  if (how == null || !context.mounted) return false;
  return tell(context, hub.sync!.act('chat_stop', {'person': id, 'days': how.days, 'reason': how.reason}), done: '$name can\'t write in chat now.');
}

class _StopDialog extends StatefulWidget {
  const _StopDialog(this.name);

  final String name;

  @override
  State<_StopDialog> createState() => _StopDialogState();
}

class _StopDialogState extends State<_StopDialog> {
  final _reason = TextEditingController();
  int _days = 7;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text('Stop ${widget.name}?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('They can read, and write in no chat. They are told until when, and not why.'),
          const SizedBox(height: 8),
          RadioGroup<int>(
            groupValue: _days,
            onChanged: (v) => setState(() => _days = v!),
            child: const Column(children: [
              RadioListTile(value: 1, title: Text('1 day'), contentPadding: EdgeInsets.zero),
              RadioListTile(value: 7, title: Text('7 days'), contentPadding: EdgeInsets.zero),
              RadioListTile(value: 30, title: Text('30 days'), contentPadding: EdgeInsets.zero),
              RadioListTile(value: 0, title: Text('Until staff lift it'), contentPadding: EdgeInsets.zero),
            ]),
          ),
          TextField(
              key: const Key('stop-reason'), controller: _reason, maxLength: 200, decoration: const InputDecoration(labelText: 'Why? Only staff see it', counterText: '')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              key: const Key('stop-yes'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              onPressed: () => Navigator.pop(context, (days: _days == 0 ? null : _days, reason: _reason.text)),
              child: const Text('Stop')),
        ],
      );
}

/// Waits for an act and says how it went.
Future<bool> tell(BuildContext context, Future<String?> act, {String? done}) async {
  final problem = await act;
  if (context.mounted && (problem ?? done) != null) showMessage(context, (problem ?? done)!);
  return problem == null;
}

/// "09:12" today, "Yesterday", or the date.
String chatWhen(int at) {
  final t = DateTime.fromMillisecondsSinceEpoch(at), day = formatDay(t);
  return day == 'Today' ? formatTime(t) : day;
}

/// The notice before the first chat, and later in the settings.
class ChatNotice extends StatelessWidget {
  const ChatNotice(this.hub, {super.key});

  final ChatHub hub;

  @override
  Widget build(BuildContext context) => TabList(children: [
        const TabTitle('Chat'),
        const SizedBox(height: 20),
        const Center(child: IconDot(Icons.smartphone, size: 72)),
        const SizedBox(height: 16),
        const Text('Before you start', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        const Text(chatNotice, textAlign: TextAlign.center),
        if (hub.second) const Padding(padding: EdgeInsets.only(top: 12), child: Text(chatSecondPhone, textAlign: TextAlign.center)),
        const SizedBox(height: 12),
        const Text(chatNever, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 24),
        FilledButton(key: const Key('chat-understand'), onPressed: hub.understand, child: const Text('I understand')),
      ]);
}

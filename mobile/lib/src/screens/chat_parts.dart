import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/chat_words.dart';
import '../element.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

/// Pieces that more than one chat screen uses.

/// The round picture of a group: its first letter on its colour.
class GroupPic extends StatelessWidget {
  const GroupPic(this.name, this.colour, {super.key, this.size = 48});

  final String name;
  final int colour;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CircleAvatar(
          radius: size / 2,
          backgroundColor: AppColors.groups[colour.clamp(0, AppColors.groups.length - 1)],
          child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size * .38, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
      );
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

/// A person in a list: coin, the name they show, Staff mark, and what stands on the right.
class PersonRow extends StatelessWidget {
  const PersonRow(this.person, {super.key, this.you = false, this.note, this.right, this.onTap});

  final ChatPerson person;
  final bool you;
  final String? note;
  final Widget? right;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Row(children: [
            PersonCoin(person),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${person.name}${you ? ' (you)' : ''}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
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
/// [runs]: the viewer runs this open group, so they may take the person out or hand the group over.
Future<void> showPerson(BuildContext context, ChatHub hub, String id, {ChatGroup? group, bool runs = false}) async {
  final p = hub.store?.person(id);
  if (p == null) return;
  final inGroup = group != null && hub.store!.people(group.id).any((x) => x.id == id);
  final what = await askWhat(
    context,
    p.name,
    [
      if (runs && inGroup && id != hub.me) ...[
        if (p.staff && group.owner != id) (key: 'owner', icon: Icons.manage_accounts_outlined, label: 'Let them run this group'),
        (key: 'remove', icon: Icons.person_remove_outlined, label: 'Remove from this group'),
      ],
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
  if (what == null || !context.mounted || group == null) return;
  if (what == 'remove' &&
      !await askFirst(context, title: 'Remove ${p.name}?', text: 'Nothing new reaches them. What their phone already has stays there.', yes: 'Remove person')) {
    return;
  }
  if (!context.mounted) return;
  await tell(context, hub.sync!.act(what == 'remove' ? 'chat_remove' : 'chat_hand_over', {'chat': group.id, 'person': id}),
      done: what == 'remove' ? '${p.name} removed.' : '${p.name} runs this group now.');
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

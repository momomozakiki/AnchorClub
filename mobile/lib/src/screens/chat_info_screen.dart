import 'package:material_ui/material_ui.dart';

import '../chat/chat_store.dart';
import '../chat/chat_words.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_form_screen.dart';
import 'chat_parts.dart';

/// Who is in a group, and what can be done with it.
class ChatInfoScreen extends StatelessWidget {
  const ChatInfoScreen(this.chat, {super.key, required this.canOpenGroups});

  final String chat;

  /// Staff with "Open chat groups". It counts only in groups they are in.
  final bool canOpenGroups;

  @override
  Widget build(BuildContext context) => ChatGuard(
        builder: (context, hub) {
          final g = hub.store!.group(chat);
          if (g == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
          final people = g.isIn ? hub.store!.people(chat) : const <ChatPerson>[];
          final runs = canOpenGroups && g.isIn, open = runs && g.state == 'open';
          void go(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
          Future<void> act(String function, {Map<String, dynamic> more = const {}, String? done}) => tell(context, hub.sync!.act(function, {'chat': chat, ...more}), done: done);
          return Scaffold(
            appBar: AppBar(title: const Text('Group info')),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              SoftCard(
                child: Column(children: [
                  GroupPic(g.name, g.colour, size: 64),
                  const SizedBox(height: 8),
                  Text(g.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  Text(hub.whyNot(g, staff: true) ?? (g.who == 'staff' ? 'Only staff can write' : 'Everyone can write'),
                      textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mute)),
                  if (open)
                    TextButton.icon(
                        key: const Key('group-edit'), icon: const Icon(Icons.edit_outlined), label: const Text('Change'), onPressed: () => go(ChatFormScreen(group: g))),
                ]),
              ),
              if (g.isIn) ...[
                CardHeading(peopleCount(people.length),
                    action: open ? TextButton(key: const Key('group-add'), onPressed: () => go(ChatAddScreen(chat)), child: const Text('Add people')) : null),
                SoftCard.list(
                  child: Column(
                    children: withLines([
                      for (final p in people)
                        PersonRow(p,
                            key: Key('person-${p.id}'),
                            you: p.id == hub.me,
                            note: g.owner == p.id ? 'Runs this group' : null,
                            right: const Icon(Icons.chevron_right, color: AppColors.mute),
                            onTap: () => showPerson(context, hub, p.id, group: g, runs: open)),
                    ]),
                  ),
                ),
                OutlinedButton(
                    key: const Key('group-leave'),
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
                    onPressed: () async {
                      if (await askFirst(context, title: 'Leave this group?', text: 'Nothing new reaches you. What is on this phone stays. You can come back within 24 hours.', yes: 'Leave group')) {
                        await act('chat_leave', done: 'You left ${g.name}.');
                      }
                    },
                    child: const Text('Leave group')),
                const SizedBox(height: 10),
              ] else if (g.state == 'left' && g.canUndo)
                OutlinedButton(key: const Key('group-undo'), onPressed: () => act('chat_undo', done: 'You are back.'), child: const Text('Come back to this group')),
              if (open)
                OutlinedButton(
                    key: const Key('group-close'),
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
                    onPressed: () async {
                      if (await askFirst(context, title: 'Close this group?', text: 'Nobody can write. It can be opened again for 30 days.', yes: 'Close group')) {
                        await act('chat_close', more: {'shut': true});
                      }
                    },
                    child: const Text('Close group'))
              else if (runs)
                OutlinedButton(key: const Key('group-reopen'), onPressed: () => act('chat_close', more: {'shut': false}), child: const Text('Open again')),
            ]),
          );
        },
      );
}

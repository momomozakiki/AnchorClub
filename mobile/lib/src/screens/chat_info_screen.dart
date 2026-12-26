import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/chat_words.dart';
import '../chat/file_make.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_form_screen.dart';
import 'chat_parts.dart';

/// Who is in a group, and what can be done with it.
class ChatInfoScreen extends StatelessWidget {
  const ChatInfoScreen(this.chat, {super.key});

  final String chat;

  Future<void> _picture(BuildContext context, ChatHub hub) async {
    try {
      final picked = await hub.phoneFiles.photo(camera: false);
      if (picked == null) return;
      final small = await hub.phoneFiles.readyPicture(picked.bytes);
      if (context.mounted) await tell(context, sendPicture(hub, chat, small, quiet: false), done: 'Picture changed.');
    } on FileTrouble catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ChatGuard(
        builder: (context, hub) {
          final g = hub.store!.group(chat);
          if (g == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
          final people = g.isIn ? hub.store!.people(chat) : const <ChatPerson>[];
          // Staff with "Open chat groups". It counts only in groups they are in.
          final runs = hub.rights.openGroups && g.isIn && g.isGroup, open = runs && g.state == 'open';
          void go(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
          Future<void> act(String function, {Map<String, dynamic> more = const {}, String? done}) => tell(context, hub.sync!.act(function, {'chat': chat, ...more}), done: done);
          return Scaffold(
            appBar: AppBar(title: Text(g.isGroup ? 'Group info' : 'Chat info')),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              SoftCard(
                child: Column(children: [
                  ChatPic(g, hub.me, size: 64),
                  const SizedBox(height: 8),
                  Text(g.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  Text((g.state == 'open' ? null : hub.whyNot(g)) ?? switch (g.sort) { 'club' => clubReads, 'direct' => 'Only the two of you read this chat.', _ => g.who == 'staff' ? 'Only staff can write' : 'Everyone can write' },
                      textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mute)),
                  if (open)
                    TextButton.icon(
                        key: const Key('group-edit'), icon: const Icon(Icons.edit_outlined), label: const Text('Change'), onPressed: () => go(ChatFormScreen(group: g))),
                  if (open && hub.filesOn && hub.whyNot(g) == null)
                    TextButton.icon(
                        key: const Key('group-picture'),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: Text(g.picture == null ? 'Choose a picture' : 'Change the picture'),
                        onPressed: () => _picture(context, hub)),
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
                            onTap: () => showPerson(context, hub, p.id, group: g)),
                    ]),
                  ),
                ),
                if (g.sort != 'club')
                  OutlinedButton(
                    key: const Key('group-leave'),
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
                    onPressed: () async {
                      if (await askFirst(context, title: g.isGroup ? 'Leave this group?' : 'Leave this chat?', text: g.isGroup ? 'Nothing new reaches you. What is on this phone stays. You can come back within 24 hours.' : 'Then nobody can write in it any more. What is on this phone stays.', yes: g.isGroup ? 'Leave group' : 'Leave chat')) {
                        await act('chat_leave', done: g.isGroup ? 'You left ${g.name}.' : 'You left this chat.');
                      }
                    },
                    child: Text(g.isGroup ? 'Leave group' : 'Leave chat')),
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

/// Gives a group its picture. [quiet]: the same one once more, for people who were just added, without a line in the group.
Future<String?> sendPicture(ChatHub hub, String chat, Uint8List picture, {required bool quiet}) =>
    hub.sync!.act('chat_picture', {'chat': chat, 'id': ChatStore.newId(), 'picture': base64.encode(picture), 'quiet': quiet});

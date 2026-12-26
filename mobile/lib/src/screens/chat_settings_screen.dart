import 'package:material_ui/material_ui.dart';

import '../chat/chat_sync.dart';
import '../chat/chat_words.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_file_screens.dart';
import 'chat_parts.dart';

/// Chat settings: the notice, the lock, and the member's phones.
class ChatSettingsScreen extends StatelessWidget {
  const ChatSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => ChatGuard(
        builder: (context, hub) {
          final s = hub.sync!;
          final mine = s.phones.where((p) => p['this'] == true).firstOrNull;
          final others = [for (final p in s.phones) if (p['this'] != true) p];
          return Scaffold(
            appBar: AppBar(title: const Text('Chat settings')),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              const NoticeCard(chatNotice, icon: Icons.smartphone),
              SoftCard.list(
                child: SwitchListTile(
                  key: const Key('chat-lock'),
                  contentPadding: EdgeInsets.zero,
                  value: hub.lockOn,
                  title: const Text('Lock chat', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  subtitle: const Text('Asks for your fingerprint, face or phone PIN when you come back after a minute.', style: TextStyle(fontSize: 12)),
                  onChanged: (on) => tell(context, hub.setLock(on)),
                ),
              ),
              if (hub.alerts.here || hub.alerts.on && hub.alerts.blocked)
                SoftCard.list(
                  child: SwitchListTile(
                    key: const Key('chat-alerts'),
                    contentPadding: EdgeInsets.zero,
                    value: hub.alerts.on,
                    title: const Text('Alerts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    subtitle: Text(hub.alerts.blocked ? alertsBlocked : alertsAbout, style: const TextStyle(fontSize: 12)),
                    onChanged: (on) => tell(context, hub.alerts.set(on)),
                  ),
                ),
              if (hub.filesOn || hub.store!.myFiles.isNotEmpty)
                SoftCard.list(
                  child: MenuRow(
                      key: const Key('chat-files'),
                      icon: Icons.folder_outlined,
                      title: 'My files',
                      subtitle: 'Photos and documents on this phone',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ChatMyFilesScreen()))),
                ),
              CardHeading('Phones', action: Text('${s.phones.isEmpty ? 1 : s.phones.length} of 2', style: const TextStyle(color: AppColors.mute))),
              SoftCard.list(
                child: Column(
                  children: withLines([
                    MenuRow(icon: Icons.smartphone, title: 'This phone', subtitle: mine == null ? 'Not using chat right now' : 'Using it now'),
                    for (final p in others) PhoneRow(p, onOut: () => dropPhone(context, s, p)),
                  ]),
                ),
              ),
              if (hub.blocked.isNotEmpty) ...[
                const CardHeading('Blocked people'),
                SoftCard.list(
                  child: Column(
                    children: withLines([
                      for (final b in hub.blocked)
                        Row(children: [
                          Expanded(child: MenuRow(icon: Icons.block, title: '${b['name']}')),
                          TextButton(
                              key: Key('unblock-${b['id']}'),
                              onPressed: () => tell(context, s.act('chat_block', {'person': b['id'], 'hide': false}), done: 'Unblocked.'),
                              child: const Text('Unblock')),
                        ]),
                    ]),
                  ),
                ),
              ],
              if (hub.contact != null) SoftCard.list(child: MenuRow(key: const Key('chat-contact'), icon: Icons.support_agent, title: 'Questions about chat?', subtitle: hub.contact)),
              if (hub.rights.settings)
                SoftCard.list(
                  child: SwitchListTile(
                    key: const Key('chat-pause'),
                    contentPadding: EdgeInsets.zero,
                    value: hub.paused,
                    title: const Text('Pause all chat', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    subtitle: const Text('Nobody can write until you turn it off. The chat rules and the contact are on the website, under Chat.', style: TextStyle(fontSize: 12)),
                    onChanged: (on) async {
                      if (on && !await askFirst(context, title: 'Pause all chat?', text: 'Nobody in the club can write until somebody turns it on again. Everybody can still read.', yes: 'Pause')) return;
                      if (context.mounted) await tell(context, s.act('chat_pause', {'shut': on}), done: on ? 'All chat is paused.' : 'Chat is on again.');
                    },
                  ),
                ),
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text(chatNever, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
          );
        },
      );
}

/// One of the member's other phones, with a way to log it out.
class PhoneRow extends StatelessWidget {
  const PhoneRow(this.phone, {super.key, required this.onOut});

  final Map<String, dynamic> phone;
  final VoidCallback onOut;

  @override
  Widget build(BuildContext context) {
    String day(String k) => formatDay(DateTime.fromMillisecondsSinceEpoch(phone[k] as int));
    return Row(children: [
      Expanded(child: MenuRow(icon: Icons.smartphone, title: '${phone['name']}', subtitle: 'Added ${day('added')}, last used ${day('seen')}')),
      TextButton(key: Key('phone-out-${phone['id']}'), onPressed: onOut, child: const Text('Log out')),
    ]);
  }
}

Future<void> dropPhone(BuildContext context, ChatSync s, Map<String, dynamic> phone) async {
  final sure = await askFirst(context,
      title: 'Log out ${phone['name']}?', text: 'It is logged out of AnchorClub at once. The chats that are on it stay there, and only you can open them.', yes: 'Log it out');
  if (sure && context.mounted) await tell(context, s.dropPhone(phone['id'] as String), done: 'Logged out.');
}

import 'package:material_ui/material_ui.dart';

import '../chat/chat_sync.dart';
import '../chat/chat_words.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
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
              CardHeading('Phones', action: Text('${s.phones.isEmpty ? 1 : s.phones.length} of 2', style: const TextStyle(color: AppColors.mute))),
              SoftCard.list(
                child: Column(
                  children: withLines([
                    MenuRow(icon: Icons.smartphone, title: 'This phone', subtitle: mine == null ? 'Not using chat right now' : 'Using it now'),
                    for (final p in others) PhoneRow(p, onOut: () => dropPhone(context, s, p)),
                  ]),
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

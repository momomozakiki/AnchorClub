import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/chat_sync.dart';
import '../chat/chat_words.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_form_screen.dart';
import 'chat_parts.dart';
import 'chat_report_screen.dart';
import 'chat_rules_screen.dart';
import 'chat_screen.dart';
import 'chat_settings_screen.dart';

/// The Chat tab: the member's groups, newest first.
class ChatListScreen extends StatelessWidget {
  const ChatListScreen({super.key});

  void _open(BuildContext context, Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.chatOf(context);
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        if (hub.problem != null) {
          return TabList(children: [const TabTitle('Chat'), NoticeCard(hub.problem!, icon: Icons.warning_amber, action: 'Try again', onAction: hub.start)]);
        }
        final s = hub.sync;
        if (s == null) return const Center(child: CircularProgressIndicator());
        if (hub.locked) return ChatLocked(hub);
        if (!hub.understood || hub.lost) return ChatNotice(hub);
        return _list(context, hub, s);
      },
    );
  }

  Widget _list(BuildContext context, ChatHub hub, ChatSync s) {
    final groups = hub.groups;
    return ListView.builder(
      key: const PageStorageKey('chat-list'),
      padding: tabPadding(context),
      itemCount: groups.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) return _top(context, hub, s);
        if (i <= groups.length) return _row(context, hub, groups[i - 1], first: i == 1, last: i == groups.length);
        if (groups.isNotEmpty) return const SizedBox(height: 8);
        return SoftCard(
          child: Column(children: [
            const IconDot(Icons.chat_bubble_outline, size: 56),
            const SizedBox(height: 10),
            const Text('No groups yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
                hub.rights.openGroups
                    ? 'Open a group, or wait for another admin to add you to one.'
                    : 'An admin adds you to groups. When they do, the group shows up here.',
                textAlign: TextAlign.center),
          ]),
        );
      },
    );
  }

  Widget _top(BuildContext context, ChatHub hub, ChatSync s) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: TabTitle('Chat')),
          IconButton(
              key: const Key('chat-settings'),
              tooltip: 'Chat settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => _open(context, const ChatSettingsScreen())),
        ]),
        if (s.state == ChatState.shut) const NoticeCard('Chat isn\'t open to you right now. You can still read what is on this phone.', textKey: Key('chat-shut'), icon: Icons.pause_circle_outline),
        if (s.state == ChatState.loggedOut)
          const NoticeCard('This phone was logged out of chat. Log out of the app under Me, then log in again.', textKey: Key('chat-out'), icon: Icons.phonelink_erase_outlined),
        if (s.state == ChatState.twoPhones) _twoPhones(context, s),
        for (final p in hub.newPhones)
          NoticeCard('A new phone was added to your chat: ${p['name']}. If it isn\'t yours, log it out in Chat settings and change your password.',
              textKey: const Key('new-phone'), icon: Icons.phonelink_ring_outlined, action: 'OK', onAction: hub.phonesSeen),
        if (s.problem != null) NoticeCard(s.problem!, textKey: const Key('chat-problem'), icon: Icons.sd_card_alert_outlined),
        if (s.offline && s.problem == null)
          const Padding(
            padding: EdgeInsets.fromLTRB(2, 0, 2, 12),
            child: Row(children: [
              Icon(Icons.cloud_off_outlined, size: 18, color: AppColors.mute),
              SizedBox(width: 8),
              Expanded(child: Text('No connection. New messages come when you are online again.', style: TextStyle(fontSize: 13, color: AppColors.mute))),
            ]),
          ),
        if (hub.alerts.undecided && hub.groups.isNotEmpty)
          SoftCard(
            key: const Key('alerts-offer'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.notifications_none, color: AppColors.blue),
                SizedBox(width: 12),
                Expanded(child: Text('Turn on alerts? Your phone then shows "New message" while the app is closed. Never the words, and never who wrote.')),
              ]),
              OverflowBar(alignment: MainAxisAlignment.end, children: [
                TextButton(key: const Key('alerts-no'), onPressed: () => tell(context, hub.alerts.set(false)), child: const Text('Not now')),
                TextButton(key: const Key('alerts-yes'), onPressed: () => tell(context, hub.alerts.set(true), done: 'Alerts are on.'), child: const Text('Turn on')),
              ]),
            ]),
          ),
        if (hub.halt != null) NoticeCard(hub.halt!, textKey: const Key('chat-halt'), icon: Icons.pause_circle_outline),
        if (hub.rules != null && s.state == ChatState.open)
          NoticeCard('Before you write, read the chat rules.',
              textKey: const Key('chat-rules'), icon: Icons.menu_book_outlined, action: 'Read them', onAction: () => _open(context, const ChatRulesScreen())),
        if (hub.talkOn && !hub.rights.staff && !hub.groups.any((g) => g.sort == 'club' && g.isIn))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: OutlinedButton.icon(
                key: const Key('write-club'),
                icon: const Icon(Icons.support_agent),
                label: const Text('Write to the club'),
                onPressed: () async {
                  if (await askFirst(context, title: 'Write to the club?', text: '$clubReads The other members can\'t.', yes: 'Open the chat', red: false) && context.mounted) {
                    await openTalk(context, hub, 'chat_club', const {});
                  }
                }),
          ),
        if (hub.mayWriteToOne)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: OutlinedButton.icon(
                key: const Key('write-one'), icon: const Icon(Icons.chat_outlined), label: const Text('Write to one person'), onPressed: () => _open(context, const ChatOneScreen())),
          ),
        if (hub.rights.openGroups)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: OutlinedButton.icon(
                key: const Key('open-group'),
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Open a group'),
                onPressed: () => _open(context, const ChatFormScreen())),
          ),
        if (hub.rights.moderate)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: OutlinedButton.icon(
                key: const Key('reports'),
                icon: Badge(isLabelVisible: hub.reports > 0, label: Text('${hub.reports}'), backgroundColor: AppColors.red, child: const Icon(Icons.flag_outlined)),
                label: const Text('Reports'),
                onPressed: () => _open(context, const ChatReportsScreen())),
          ),
      ]);

  Widget _twoPhones(BuildContext context, ChatSync s) => SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Chat works on two phones at most. Log one of them out to use it here.'),
          for (final p in s.phones) PhoneRow(p, onOut: () => dropPhone(context, s, p)),
        ]),
      );

  /// One row. The rows look like one card, and only those on the screen are made.
  Widget _row(BuildContext context, ChatHub hub, ChatGroup g, {required bool first, required bool last}) {
    final tag = switch (g.state) {
      'closed' => 'Closed',
      'left' => 'You left',
      'removed' => 'You were removed',
      'over' => 'Gone',
      _ when g.sort == 'club' && g.withId != hub.me => 'Club chat',
      _ when g.sort == 'direct' => 'One to one',
      _ when g.who == 'staff' => 'Only staff write',
      _ => null,
    };
    final unread = g.isIn ? g.unread : 0;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.vertical(top: Radius.circular(first ? 22 : 0), bottom: Radius.circular(last ? 22 : 0)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('group-${g.id}'),
        onTap: () => _open(context, ChatScreen(g.id)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: first ? null : const Border(top: BorderSide(color: AppColors.line))),
          child: Row(children: [
            ChatPic(g, hub.me),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                Text(hub.previewOf(g).replaceAll('\n', ' '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: AppColors.mute)),
                if (tag != null) Padding(padding: const EdgeInsets.only(top: 4), child: Tag(tag)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (g.newest != null) Text(chatWhen(g.newest!.at), style: const TextStyle(fontSize: 12, color: AppColors.mute)),
              const SizedBox(height: 4),
              if (unread > 0 && g.named) Text('@', semanticsLabel: 'You are mentioned', style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.blue)),
              if (unread > 0) Badge(label: Text('$unread', semanticsLabel: '$unread unread'), backgroundColor: AppColors.red),
            ]),
          ]),
        ),
      ),
    );
  }
}

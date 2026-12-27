import 'package:material_ui/material_ui.dart';

import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/chat_sync.dart';
import '../element.dart';
import '../format.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_form_screen.dart';
import 'chat_parts.dart';
import 'chat_rules_screen.dart';
import 'chat_screen.dart';

/// The Members tab of chat: everybody who has joined. A tap on somebody goes to the chat with them.
class ChatMembersTab extends StatelessWidget {
  const ChatMembersTab({super.key});

  @override
  Widget build(BuildContext context) => ChatTab(
        title: 'Members',
        builder: (context, hub) => PeoplePicker(
          hub: hub,
          chosen: const {},
          onChanged: () {},
          padding: tabPadding(context),
          top: const TabTitle('Members'),
          under: !hub.mayWriteToClub
              ? null
              : SoftCard.list(
                  child: InkWell(
                    key: const Key('pick-club'),
                    onTap: () => writeToClub(context, hub),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 60),
                      child: const Row(children: [
                        IconDot(Icons.support_agent, size: 40),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('The club', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                            Text('All staff read it and can answer', style: TextStyle(fontSize: 12, color: AppColors.mute)),
                          ]),
                        ),
                        Icon(Icons.chat_bubble_outline, size: 20, color: AppColors.blue),
                      ]),
                    ),
                  ),
                ),
          onPick: (p) => talkTo(context, hub, p),
        ),
      );
}

String _notOnChat(String name) => '$name hasn\'t opened chat yet, so a message can\'t reach them.';
String _blocked(String name) => 'You blocked $name. Unblock them under Settings first.';

/// Goes to the chat with one person. Without one, to an empty page: they are told only when the first message goes out.
Future<void> talkTo(BuildContext context, ChatHub hub, ChatPerson p) async {
  final chat = hub.talkWith(p.id);
  if (chat == null && hub.isBlocked(p.id)) return showMessage(context, _blocked(p.name));
  if (chat == null && !p.onChat) return showMessage(context, _notOnChat(p.name));
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => chat == null ? ChatFirstScreen(p) : ChatScreen(chat)));
}

/// Before the first message to somebody: who they are, and the box to write in. Send opens the chat.
class ChatFirstScreen extends StatefulWidget {
  const ChatFirstScreen(this.person, {super.key});

  final ChatPerson person;

  @override
  State<ChatFirstScreen> createState() => _ChatFirstScreenState();
}

class _ChatFirstScreenState extends State<ChatFirstScreen> {
  final _text = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(ChatHub hub) async {
    final text = _text.text.trim();
    if (_busy || text.isEmpty) return;
    if (text.runes.length > 2000) return showMessage(context, 'This message is too long (2,000 characters at most).');
    setState(() => _busy = true);
    final sync = hub.sync!, r = await sync.openChat('chat_direct', {'person': widget.person.id});
    // Send was pressed, so it goes out, also when the member has left this page meanwhile. Not after a log out.
    if (r.id != null && hub.sync == sync) sync.send(r.id!, text);
    if (!mounted) return;
    if (r.id == null) {
      setState(() => _busy = false);
      return showMessage(context, r.problem!);
    }
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ChatScreen(r.id!)));
  }

  @override
  Widget build(BuildContext context) => ChatGuard(builder: (context, hub) {
        final p = widget.person, e = ClubElement.parse(p.element);
        final whyNot = hub.halt ??
            (hub.sync!.state == ChatState.shut ? 'Chat isn\'t open to you right now.' : null) ??
            (hub.mayWriteToOne ? null : 'Writing to one person is turned off right now.') ??
            (hub.isBlocked(p.id) ? _blocked(p.name) : null);
        return Scaffold(
          appBar: AppBar(title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          body: Column(children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(children: [
                    PersonCoin(p, size: 72),
                    const SizedBox(height: 12),
                    Text(p.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    if (p.staff) const Padding(padding: EdgeInsets.only(top: 6), child: Tag('Staff', icon: Icons.verified_outlined)),
                    const SizedBox(height: 6),
                    // Nobody can pose as another member (docs/chat.md, D15).
                    Text('Registered name: ${p.registered ?? p.name}', key: const Key('registered'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mute)),
                    Text('Earth Card ID No. ${formatMemberNo(p.card)}', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mute)),
                    if (e != null) Text('Element: ${e.label}', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mute)),
                    const SizedBox(height: 18),
                    const Text('Only the two of you read this chat.', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
            Material(
              color: Colors.white,
              child: SafeArea(
                top: false,
                child: whyNot != null
                    ? Padding(padding: const EdgeInsets.all(16), child: Text(whyNot, key: const Key('cant-write'), textAlign: TextAlign.center))
                    : hub.rules != null
                        ? Padding(
                            padding: const EdgeInsets.all(12),
                            child: SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                  key: const Key('rules-first'),
                                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ChatRulesScreen())),
                                  child: const Text('Read the chat rules to write')),
                            ),
                          )
                        : _box(hub),
              ),
            ),
          ]),
        );
      });

  Widget _box(ChatHub hub) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: MessageField(controller: _text, enabled: !_busy)),
          const SizedBox(width: 4),
          ListenableBuilder(
            listenable: _text,
            builder: (context, _) => IconButton.filled(
                key: const Key('send-message'), tooltip: 'Send', icon: const Icon(Icons.send), onPressed: _busy || _text.text.trim().isEmpty ? null : () => _send(hub)),
          ),
        ]),
      );
}

import 'package:material_ui/material_ui.dart';

import '../chat/chat_words.dart';
import '../widgets.dart';
import 'chat_parts.dart';

/// The club's chat rules, once before the first message and again when the club asks for it.
class ChatRulesScreen extends StatelessWidget {
  const ChatRulesScreen({super.key});

  @override
  Widget build(BuildContext context) => ChatGuard(
        builder: (context, hub) => Scaffold(
          appBar: AppBar(title: const Text('Chat rules')),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            SoftCard(child: Text(hub.rules?['text'] as String? ?? 'You have said yes to the rules.', style: const TextStyle(fontSize: 15, height: 1.5))),
            if (hub.contact != null) SoftCard(child: Text('Questions? ${hub.contact}')),
            const Text(chatNever, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
          ]),
          bottomNavigationBar: hub.rules == null
              ? null
              : SafeArea(
                  minimum: const EdgeInsets.all(16),
                  child: FilledButton(
                      key: const Key('rules-yes'),
                      onPressed: () async {
                        final ok = await tell(context, hub.sync!.act('chat_agree', {'rev': hub.rules!['rev']}));
                        if (ok && context.mounted) Navigator.pop(context);
                      },
                      child: const Text('I will keep to them')),
                ),
        ),
      );
}

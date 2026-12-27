import 'chat_hub.dart';
import 'chat_store.dart';
import 'file_kinds.dart';

const reportReasons = {'rude': 'Rude or hurtful', 'spam': 'Spam or a scam', 'unsuitable': 'Not suitable for the club', 'other': 'Something else'};

/// The fixed lines of chat, and how a message reads in one line.

const chatNotice =
    'Your chats are kept only on this phone. If you lose it, change it or remove the app, they are gone, and the club can\'t bring them back.';
const chatSecondPhone = 'Your old chats stay on your other phone. Save what you need before you stop using it.';
const chatNever = 'The club never asks for your password or PIN.';
const alertsAbout = 'Shows "New message" on this phone while the app is closed. Never the words, and never who wrote.';
const alertsBlocked = 'Your phone doesn\'t let AnchorClub show notifications. Allow them in the phone\'s settings, under Apps.';
const blockedWords = 'Message from somebody you blocked.';
const unknownKind = 'Update the app to see this.';
const missingWords = 'Some messages are missing here. They waited too long for this phone.';

const clubReads = 'Everybody on the club\'s staff can read this chat and answer in it.';

String peopleCount(int n) => n == 1 ? '1 person' : '$n people';

/// "Photo", or a document's name.
String fileLine(ChatMessage m) => m.isVoice ? 'Voice message' : m.isPhoto || m.fileType == null ? 'Photo' : saveName(m.fileName, m.fileType!);

extension ChatWords on ChatHub {
  /// The name a message shows. Null for one whose sender the server doesn't name any more.
  String nameOf(String? id) => id == me ? 'You' : (id == null ? null : store?.person(id)?.name) ?? 'Former member';

  /// What stands in the place of the words, or the words.
  String lineOf(ChatMessage m) => switch (m) {
        ChatMessage(goneBy: 'staff') => 'Message removed by staff',
        ChatMessage(goneBy: _?) => 'Message deleted',
        ChatMessage(:final sender) when isBlocked(sender) => blockedWords,
        ChatMessage(kind: 'gap') => missingWords,
        ChatMessage(kind: 'system') => m.body ?? 'A member closed their account',
        ChatMessage(isUnknown: true) => unknownKind,
        ChatMessage(isFile: true) => [fileLine(m), if ((m.body ?? '').isNotEmpty) m.body].join(': '),
        _ => m.body ?? '',
      };

  /// The last line under a group's name.
  String previewOf(ChatGroup g) {
    final m = g.newest;
    if (m == null) return 'No messages yet';
    return m.kind == 'system' || m.kind == 'gap' ? lineOf(m) : '${nameOf(m.sender)}: ${lineOf(m)}';
  }

  /// Why the member can't write in this group, or null. The server checks again.
  String? whyNot(ChatGroup g) => switch (g.state) {
        'left' => 'You left this ${g.isGroup ? 'group' : 'chat'}. What is on this phone stays.',
        'removed' => 'You are not in this group any more. What is on this phone stays.',
        'over' => 'This ${g.isGroup ? 'group' : 'chat'} is gone. What is on this phone stays.',
        'closed' => g.isGroup ? 'This group is closed.' : 'This chat is closed.',
        _ when halt != null => halt,
        _ when !g.isGroup && !talkOn && (g.sort == 'club' || _withStaff(g)) => 'Writing to one person or to the club is turned off right now.',
        _ when g.sort == 'direct' && !membersOn && !_withStaff(g) => 'Writing to another member is turned off right now.',
        _ when g.who == 'staff' && !rights.staff => 'Only staff can write here.',
        _ => null,
      };

  bool _withStaff(ChatGroup g) => rights.staff || store!.people(g.id).any((p) => p.staff);
}

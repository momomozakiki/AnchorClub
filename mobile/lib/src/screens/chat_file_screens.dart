import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/adts.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/chat_words.dart';
import '../chat/file_kinds.dart';
import '../chat/file_make.dart';
import '../chat/phone_files.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_parts.dart';
import 'chat_voice_parts.dart';

/// Photos and documents in chat (docs/chat-files.md): in the bubble, before they are sent, on the whole screen, sent on, and in My files.

const _full = 'This phone is full. Make some room, and try again.';

/// Lets the member pick something, shows it once more, and sends it. True when it went into the chat.
Future<bool> sendFile(BuildContext context, ChatHub hub, String chat, {String caption = '', String? replyTo}) async {
  final how = await askWhat(context, 'Send', const [
    (key: 'photo', icon: Icons.photo_library_outlined, label: 'A photo from this phone'),
    (key: 'camera', icon: Icons.photo_camera_outlined, label: 'Take a photo'),
    (key: 'document', icon: Icons.description_outlined, label: 'A document'),
  ]);
  if (how == null || !context.mounted) return false;
  final photo = how != 'document';
  final ReadyFile file;
  final String source;
  try {
    final picked = photo ? await hub.phoneFiles.photo(camera: how == 'camera') : await hub.phoneFiles.document();
    if (picked == null) return false;
    source = ChatStore.printOf(picked.bytes);
    file = await hub.phoneFiles.readyToSend(_sentBefore(hub, source) ?? picked, photo: photo);
  } on FileTrouble catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return false;
  }
  if (!context.mounted) return false;
  final words = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => ChatSendFileScreen(chat, file, caption: caption)));
  if (words == null || hub.sync == null) return false;
  try {
    hub.store!
      ..keepFile(file.details['print'] as String, file.details['type'] as String, file.bytes)
      ..noteSource(source, file.details['print'] as String);
    hub.sync!.sendFile(chat, file.details, body: words, replyTo: replyTo);
    return true;
  } on FileSystemException {
    if (context.mounted) showMessage(context, _full);
    return false;
  }
}

/// The version of the same photo that this phone sent before: then there is still one copy, on every phone.
PickedFile? _sentBefore(ChatHub hub, String source) {
  final print = hub.store?.sentAs(source), f = print == null ? null : hub.store!.myFiles.where((f) => f.print == print).firstOrNull;
  try {
    return f == null ? null : (bytes: f.file.readAsBytesSync(), name: f.name ?? '');
  } on FileSystemException {
    return null;
  }
}

/// What is about to be sent, and the words that go with it.
class ChatSendFileScreen extends StatefulWidget {
  const ChatSendFileScreen(this.chat, this.file, {super.key, this.caption = ''});

  final String chat, caption;
  final ReadyFile file;

  @override
  State<ChatSendFileScreen> createState() => _ChatSendFileScreenState();
}

class _ChatSendFileScreenState extends State<ChatSendFileScreen> {
  late final _words = TextEditingController(text: widget.caption);

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChatGuard(builder: (context, hub) {
        final d = widget.file.details, type = d['type'] as String, photo = type.startsWith('image/'), g = hub.store!.group(widget.chat);
        return Scaffold(
          appBar: AppBar(title: Text('Send to ${g?.name ?? 'this group'}')),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            if (photo)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .5),
                child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(widget.file.bytes, fit: BoxFit.contain, semanticLabel: 'The photo you chose')),
              )
            else
              SoftCard.list(child: MenuRow(icon: Icons.description_outlined, title: saveName(d['name'] as String?, type), subtitle: '${kindName(type)}, ${sizeText(d['size'] as int)}')),
            const SizedBox(height: 14),
            TextField(
              key: const Key('caption'),
              controller: _words,
              maxLength: 2000,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Words with it (optional)', counterText: ''),
            ),
            if (photo)
              const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Where and when it was taken is left out.', style: TextStyle(fontSize: 12, color: AppColors.mute))),
          ]),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.all(16),
            child: FilledButton(key: const Key('file-send'), onPressed: () => Navigator.pop(context, _words.text.trim()), child: const Text('Send')),
          ),
        );
      });
}

/// Opens a file that is on this phone: a photo here, a document in the phone's own app for it. One that isn't here is fetched.
Future<void> openChatFile(BuildContext context, ChatHub hub, ChatMessage m) async {
  final f = hub.store!.file(m.id);
  if (f == null) return;
  if (f.state == 'removed') return showMessage(context, 'The club removed this file.');
  if (!f.here) {
    if (hub.sync!.files.moving.contains(m.id)) return;
    await tell(context, hub.sync!.files.fetch(m.id));
    return;
  }
  if (f.isPhoto) {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatPhotoScreen(m.id)));
  } else {
    await tell(context, hub.phoneFiles.show(f.file, f.type));
  }
}

Future<void> shareChatFile(BuildContext context, ChatHub hub, File file, String type, String? name) async {
  try {
    await hub.phoneFiles.share(file, type, saveName(name, type));
  } catch (_) {
    if (context.mounted) showMessage(context, 'This file can\'t be shared right now.');
  }
}

/// A file in its bubble.
class ChatFileView extends StatelessWidget {
  const ChatFileView(this.hub, this.message, {super.key, required this.ink});

  final ChatHub hub;
  final ChatMessage message;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final f = hub.store!.file(message.id);
    if (f == null) return Text(unknownKind, style: TextStyle(fontStyle: FontStyle.italic, color: ink));
    final moving = hub.sync!.files.moving.contains(message.id), mine = message.sender == hub.me;
    if (f.isVoice && f.here) {
      return VoiceRow(hub, message.id, f.file, hub.lengthOf(f), ink: ink, dot: !mine && !message.played, onPlay: mine || message.played
          ? null
          : () {
              hub.store!.played(message.id);
              hub.sync!.changed();
            });
    }
    final note = f.here
        ? null
        : f.state == 'removed'
            ? 'Removed by the club.'
            : moving
                ? 'Getting it'
                : switch (f.state) {
                    'waiting' => 'Tap to get it',
                    'asked' => 'Asked for. It comes when a phone that has it connects.',
                    _ => mine ? 'Not on this phone any more. Tap to ask for it.' : 'Not on this phone. Tap to ask for it again.',
                  };
    final what = f.isPhoto ? 'Photo' : f.isVoice ? 'Voice message, ${lengthText(f.said)}' : '${saveName(f.name, f.type)}, ${kindName(f.type)}, ${sizeText(f.size)}';
    return Semantics(
      button: f.state != 'removed',
      label: [what, if (note == null) 'Open' else note].join('. '),
      excludeSemantics: true,
      child: InkWell(
        key: Key('file-${message.id}'),
        onTap: f.state == 'removed' ? null : () => openChatFile(context, hub, message),
        child: f.isPhoto ? _photo(f, note, moving) : _document(f, note, moving),
      ),
    );
  }

  Widget _photo(ChatFile f, String? note, bool moving) => LayoutBuilder(builder: (context, box) {
        if (f.state == 'removed') return _line(Icons.hide_image_outlined, note!);
        final wide = min(box.maxWidth, 260.0), high = min(wide / f.shape, 320.0), small = f.preview;
        Widget low() => small == null ? const ColoredBox(color: AppColors.page) : Image.memory(small, fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.page));
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: wide,
            height: high,
            child: Stack(fit: StackFit.expand, children: [
              low(),
              if (f.here)
                Image.file(f.file, fit: BoxFit.cover, cacheWidth: (wide * MediaQuery.devicePixelRatioOf(context)).round(), gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox())
              else
                ColoredBox(
                  color: Colors.black45,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: moving
                          ? const SizedBox.square(dimension: 32, child: CircularProgressIndicator(color: Colors.white))
                          : Text(note!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                  ),
                ),
            ]),
          ),
        );
      });

  Widget _document(ChatFile f, String? note, bool moving) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          moving ? SizedBox.square(dimension: 32, child: CircularProgressIndicator(color: ink, strokeWidth: 3)) : Icon(f.isVoice ? Icons.mic : Icons.description_outlined, size: 32, color: ink),
          const SizedBox(width: 10),
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(f.isVoice ? 'Voice message' : saveName(f.name, f.type), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ink)),
              Text([f.isVoice ? lengthText(f.said) : '${kindName(f.type)}, ${sizeText(f.size)}', ?note].join('. '), style: TextStyle(fontSize: 12, color: ink.withValues(alpha: .85))),
            ]),
          ),
        ]),
      );

  Widget _line(IconData icon, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 20, color: ink),
        const SizedBox(width: 8),
        Flexible(child: Text(text, style: TextStyle(fontStyle: FontStyle.italic, color: ink))),
      ]);
}

/// A photo on the whole screen, to look at closely.
class ChatPhotoScreen extends StatelessWidget {
  const ChatPhotoScreen(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => ChatGuard(builder: (context, hub) {
        final m = hub.store!.message(message), f = hub.store!.file(message);
        final there = m != null && m.goneBy == null && f != null && f.here;
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: Text(m == null ? 'Photo' : hub.nameOf(m.sender)),
            actions: [
              if (there) IconButton(key: const Key('photo-share'), tooltip: 'Save or share', icon: const Icon(Icons.share_outlined), onPressed: () => shareChatFile(context, hub, f.file, f.type, f.name)),
            ],
          ),
          body: there
              ? InteractiveViewer(maxScale: 6, child: SizedBox.expand(child: Image.file(f.file, fit: BoxFit.contain, semanticLabel: 'Photo from ${hub.nameOf(m.sender)}', errorBuilder: (_, _, _) => const _Gone())))
              : const _Gone(),
        );
      });
}

class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) => const Center(child: Text('This photo isn\'t here any more.', style: TextStyle(color: Colors.white)));
}

/// Another group for a file that is on this phone. It sends a second message, and there is still one file (D4).
class ChatSendOnScreen extends StatelessWidget {
  const ChatSendOnScreen(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => ChatGuard(builder: (context, hub) {
        final f = hub.store!.file(message);
        final groups = [for (final g in hub.groups) if (g.isIn && hub.whyNot(g) == null) g];
        return Scaffold(
          appBar: AppBar(title: const Text('Send on to')),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            if (f == null || !f.here)
              const NoticeCard('This file isn\'t on this phone any more.')
            else if (hub.rules != null)
              const NoticeCard('Read the chat rules first. They are in each group, below the messages.')
            else if (groups.isEmpty)
              const NoticeCard('There is no group you can write in.')
            else
              SoftCard.list(
                child: Column(
                  children: withLines([
                    for (final g in groups)
                      InkWell(
                        key: Key('to-${g.id}'),
                        onTap: () {
                          hub.sync!.sendFile(g.id, f.details, kind: f.isVoice ? 'voice' : 'file');
                          Navigator.pop(context);
                          showMessage(context, 'Sent on to ${g.name}.');
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 60),
                          child: Row(children: [
                            GroupPic(g.name, g.colour, picture: g.picture, size: 40),
                            const SizedBox(width: 12),
                            Expanded(child: Text(g.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ),
          ]),
        );
      });
}

/// Every photo, document and voice message that chat keeps on this phone. Nothing leaves it by itself; the member may erase one.
class ChatMyFilesScreen extends StatelessWidget {
  const ChatMyFilesScreen({super.key});

  @override
  Widget build(BuildContext context) => ChatGuard(builder: (context, hub) {
        final files = hub.store!.myFiles, bytes = files.fold(0, (n, f) => n + f.size);
        return Scaffold(
          appBar: AppBar(title: const Text('My files')),
          body: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: files.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return NoticeCard(
                    files.isEmpty
                        ? 'No photos, documents or voice messages yet. What you send and get in chat is kept here, on this phone only.'
                        : '${files.length == 1 ? '1 file' : '${files.length} files'}, ${sizeText(bytes)}. They are on this phone only, once each, and stay until you erase them.',
                    icon: Icons.folder_outlined);
              }
              final f = files[i - 1], photo = f.type.startsWith('image/'), voice = f.type.startsWith('audio/');
              final chats = {for (final m in f.uses) hub.store!.group(m.chat)?.name}.nonNulls;
              final name = photo ? 'Photo' : voice ? 'Voice message' : saveName(f.name, f.type);
              void open() => photo
                  ? Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatPictureScreen(name, f.file.readAsBytesSync())))
                  : voice
                      ? tell(context, hub.player.toggle(f.print, f.file, soundOf(f.file.readAsBytesSync()).length))
                      : tell(context, hub.phoneFiles.show(f.file, f.type));
              return Material(
                color: Colors.white,
                child: InkWell(
                  key: Key('mine-${f.print}'),
                  onTap: open,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(children: [
                      SizedBox.square(
                        dimension: 48,
                        child: photo
                            ? ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(f.file, fit: BoxFit.cover, cacheWidth: 144, excludeFromSemantics: true, errorBuilder: (_, _, _) => const IconDot(Icons.image_outlined, size: 48)))
                            : voice
                                ? ListenableBuilder(listenable: hub.player, builder: (_, _) => IconDot(hub.player.isPlaying(f.print) ? Icons.pause : Icons.mic, size: 48))
                                : const IconDot(Icons.description_outlined, size: 48),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                          Text('${photo || voice ? '' : '${kindName(f.type)}, '}${sizeText(f.size)}, ${formatDay(DateTime.fromMillisecondsSinceEpoch(f.savedAt))}', style: const TextStyle(fontSize: 12, color: AppColors.mute)),
                          Text(chats.isEmpty ? 'In no chat any more' : 'In ${chats.join(', ')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.mute)),
                        ]),
                      ),
                      IconButton(
                        key: Key('mine-menu-${f.print}'),
                        tooltip: 'Actions for $name',
                        icon: const Icon(Icons.more_vert, color: AppColors.mute),
                        onPressed: () async {
                          final what = await askWhat(context, name, const [
                            (key: 'open', icon: Icons.open_in_new, label: 'Open'),
                            (key: 'share', icon: Icons.share_outlined, label: 'Save or share'),
                            (key: 'erase', icon: Icons.delete_outline, label: 'Erase from this phone'),
                          ]);
                          if (!context.mounted) return;
                          if (what == 'open') open();
                          if (what == 'share') return shareChatFile(context, hub, f.file, f.type, f.name);
                          if (what != 'erase' ||
                              !await askFirst(context,
                                  title: 'Erase from this phone?', text: 'Every message on this phone that shows it loses it. Others keep theirs. You can ask for it again, as long as the sender still has it.', yes: 'Erase')) {
                            return;
                          }
                          await hub.player.stop();
                          final done = hub.store!.eraseFile(f.print);
                          hub.sync!.changed();
                          if (context.mounted) showMessage(context, done ? 'Erased from this phone.' : 'A message with this file is still waiting to be sent.');
                        },
                      ),
                    ]),
                  ),
                ),
              );
            },
          ),
        );
      });
}

/// A picture that is only shown.
class ChatPictureScreen extends StatelessWidget {
  const ChatPictureScreen(this.title, this.bytes, {super.key});

  final String title;
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => ChatGuard(
        builder: (context, hub) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(title: Text(title)),
          body: InteractiveViewer(maxScale: 6, child: SizedBox.expand(child: Image.memory(bytes, fit: BoxFit.contain, semanticLabel: title, errorBuilder: (_, _, _) => const _Gone()))),
        ),
      );
}

/// Staff take a file away from every phone (D6). True when it is done.
Future<bool> removeFile(BuildContext context, ChatHub hub, String message) async {
  final how = await showDialog<({String reason, bool never})>(context: context, builder: (_) => const _RemoveFileDialog());
  if (how == null || !context.mounted) return false;
  return tell(context, hub.sync!.act('chat_file_remove', {'message': message, 'reason': how.reason, 'never': how.never}), done: 'File removed. It goes from each phone the next time it connects.');
}

class _RemoveFileDialog extends StatefulWidget {
  const _RemoveFileDialog();

  @override
  State<_RemoveFileDialog> createState() => _RemoveFileDialogState();
}

class _RemoveFileDialogState extends State<_RemoveFileDialog> {
  final _reason = TextEditingController();
  bool _never = true;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Remove this file everywhere?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('It is erased from every phone and from every group it was sent to, the next time each phone connects. This can\'t be undone. The messages stay, and it is noted who did it.'),
          const SizedBox(height: 8),
          TextField(key: const Key('remove-reason'), controller: _reason, maxLength: 200, decoration: const InputDecoration(labelText: 'Why? Only staff see it', counterText: '')),
          SwitchListTile(
              key: const Key('remove-never'), contentPadding: EdgeInsets.zero, value: _never, title: const Text('Nobody can send it again'), onChanged: (v) => setState(() => _never = v)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              key: const Key('remove-yes'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              onPressed: () => Navigator.pop(context, (reason: _reason.text, never: _never)),
              child: const Text('Remove file')),
        ],
      );
}

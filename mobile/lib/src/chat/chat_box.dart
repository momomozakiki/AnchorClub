import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'chat_store.dart';
import 'phone_folder.dart';

/// Where a member's chats are on this phone, and the key that opens them: the files in the app's own folder, the key in the phone's
/// key store (Android Keystore, iPhone Keychain). The key never leaves the phone.
class ChatBox {
  const ChatBox({this.keys = _keys, this.folder = getApplicationSupportDirectory, this.hide = keepOutOfBackups});

  /// Leaves a folder out of the phone's backups.
  final Future<void> Function(String folder) hide;

  final FlutterSecureStorage keys;

  /// Not the cache folder: the phone may empty that.
  final Future<Directory> Function() folder;

  static const _keys = FlutterSecureStorage(
    aOptions: AndroidOptions(storageNamespace: 'chat'),
    // Readable while the phone is locked again after its first unlock, or messages couldn't be saved then. Not in backups.
    iOptions: IOSOptions(accountName: 'chat', accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  Future<Directory> _dir(String member) async => Directory('${(await folder()).path}/chat/$member');

  Future<bool> has(String member) async => File('${(await _dir(member)).path}/chat.db').existsSync();

  /// Opens the member's store, or makes it. [lost]: the phone had chats and has lost their key, which can happen after some system
  /// updates. They are set aside, not deleted, and chat starts empty.
  Future<({ChatStore store, bool lost, ChatStore Function() reopen})> open(String member) async {
    final dir = await _dir(member);
    await hide(dir.parent.path);
    var key = await _read(member);
    var lost = false;
    if (key == null) {
      if (File('${dir.path}/chat.db').existsSync()) {
        _setAside(dir);
        lost = true;
      }
      key = await _make(member);
    }
    ChatStore open() => ChatStore.open(dir, key!, member);
    try {
      return (store: open(), lost: lost, reopen: open);
    } on ChatStoreLocked {
      _setAside(dir);
      key = await _make(member);
      return (store: open(), lost: true, reopen: open);
    }
  }

  Future<String?> _read(String member) async {
    final String? k;
    try {
      k = await keys.read(key: member);
    } catch (_) {
      // It can't answer right now. That isn't "no key": taking it so would set the chats aside for nothing.
      throw const ChatNoKeyStore();
    }
    return k != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(k) ? k : null;
  }

  /// Makes a key and reads it back. Without a place that keeps it, chat doesn't start: words are never kept in the open.
  Future<String> _make(String member) async {
    final k = ChatStore.newKey();
    try {
      await keys.write(key: member, value: k);
    } catch (_) {
      throw const ChatNoKeyStore();
    }
    if (await _read(member) != k) throw const ChatNoKeyStore();
    return k;
  }

  void _setAside(Directory dir) => dir.renameSync('${dir.path}.locked-${DateTime.now().millisecondsSinceEpoch}');

  /// "Remove them" at Log out. The store must be closed. The key goes too, so nothing that is left could be opened.
  Future<void> remove(String member) async {
    try {
      await keys.delete(key: member);
    } catch (_) {
      // the files go all the same
    }
    final dir = await _dir(member);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// The phone can't keep a key safely, so chat can't be used on it.
class ChatNoKeyStore implements Exception {
  const ChatNoKeyStore();
}

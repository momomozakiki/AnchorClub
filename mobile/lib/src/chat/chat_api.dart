import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../server_message.dart';

/// Chat's calls to the server (database step 023). An answer is always a map with ok; no connection throws [ChatOffline].
abstract class ChatApi {
  Future<Map<String, dynamic>> call(String function, [Map<String, dynamic> args]);

  /// Puts a locked file into the club's storage. There already: that is fine, unless [again] is false. Refused: [ChatNoFile].
  Future<void> putFile(String path, Uint8List bytes, {bool again = true});

  /// Fetches a locked file. Gone or not for this member: [ChatNoFile].
  Future<Uint8List> getFile(String path);

  /// Deletes files that nobody needs any more. Whatever happens, nothing is lost.
  Future<void> binFiles(List<String> paths);

  /// Rings when there is something new for this member. A ring may be lost: the app also looks by itself.
  Stream<void> rings(String member);
}

class ChatOffline implements Exception {
  const ChatOffline();
}

/// The server was reached and stumbled. It counts as offline, and is tried again.
class ChatTrouble extends ChatOffline {
  const ChatTrouble();
}

/// The storage doesn't have this file, or not for this member.
class ChatNoFile implements Exception {
  const ChatNoFile();
}

class SupabaseChatApi implements ChatApi {
  SupabaseChatApi(this.client);
  final SupabaseClient client;

  @override
  Future<Map<String, dynamic>> call(String function, [Map<String, dynamic> args = const {}]) async {
    try {
      final r = await client.rpc(function, params: args);
      return r is Map ? r.cast<String, dynamic>() : {'ok': false, 'error': 'odd', 'message': serverMessage(null)};
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202') throw const ChatTrouble();
      // The club hasn't run the step yet.
      return {'ok': false, 'error': 'not_ready', 'message': serverMessage(e.code, notReady: 'Chat isn\'t switched on yet.')};
    } catch (_) {
      throw const ChatOffline();
    }
  }

  StorageFileApi get _files => client.storage.from('chat-files');

  /// A slow connection may take its time with 10 MB, but not for ever.
  static const _patience = Duration(minutes: 4);

  Future<T> _storage<T>(Future<T> Function() act) async {
    try {
      return await act().timeout(_patience);
    } on StorageException catch (e) {
      final code = int.tryParse(e.statusCode ?? '') ?? 500;
      if (code >= 500 || code == 429) throw const ChatTrouble();
      throw const ChatNoFile();
    } catch (_) {
      throw const ChatOffline();
    }
  }

  @override
  Future<void> putFile(String path, Uint8List bytes, {bool again = true}) => _storage(() async {
        try {
          await _files.uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'application/octet-stream'));
        } on StorageException catch (e) {
          // Up already: the answer to an earlier try was lost.
          if (!again || !(e.statusCode == '409' || e.error == 'Duplicate' || e.message.contains('already exists'))) rethrow;
        }
      });

  @override
  Future<Uint8List> getFile(String path) => _storage(() => _files.download(path));

  @override
  Future<void> binFiles(List<String> paths) async {
    try {
      await _storage(() => _files.remove(paths));
    } on ChatNoFile {
      // somebody else was faster
    }
  }

  @override
  Stream<void> rings(String member) {
    RealtimeChannel? channel;
    late final StreamController<void> out;
    out = StreamController<void>(
      onListen: () {
        // Private: the database lets each member hear only their own.
        channel = client.channel('inbox:$member', opts: const RealtimeChannelConfig(private: true))
          ..onBroadcast(event: 'chat', callback: (_) => out.add(null))
          // Connected again: something may have come in meanwhile.
          ..subscribe((status, _) => status == RealtimeSubscribeStatus.subscribed ? out.add(null) : null);
      },
      onCancel: () async {
        final c = channel;
        if (c != null) await client.removeChannel(c);
      },
    );
    return out.stream;
  }
}

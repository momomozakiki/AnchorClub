import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../server_message.dart';

/// Chat's calls to the server (database step 023). An answer is always a map with ok; no connection throws [ChatOffline].
abstract class ChatApi {
  Future<Map<String, dynamic>> call(String function, [Map<String, dynamic> args]);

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

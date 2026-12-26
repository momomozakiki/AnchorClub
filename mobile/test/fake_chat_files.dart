import 'dart:typed_data';

import 'package:anchorclub_mobile/src/chat/chat_api.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';

import 'fake_chat_api.dart';

/// A small stand-in for photos and documents on the server (database step 028) and for the storage. The real ones are tested in
/// supabase/tests/run_chat_file_tests.sh, and together with this app in test/live_chat_test.dart.
class FakeChatFiles {
  FakeChatFiles(this.server);
  final FakeChatServer server;
  bool on = true, voice = true;
  final waiting = <String, FakeWaiting>{};
  final storage = <String, Uint8List>{};
  final trash = <String>{};
  final removed = <({int no, String print, bool never})>[];
  final asks = <(String message, String phone)>{};
  final cant = <(String message, String phone)>{};
  final prints = <String, String>{};
  final reported = <String, FakeWaiting>{};
  int get rn => removed.isEmpty ? 0 : removed.last.no;

  Map<String, dynamic> care(String me) => {
        'on': on, 'voice': voice, 'rn': rn, //
        'wait': {for (final p in server.phones.values.where((p) => p.member == me)) p.id: _for(p).length},
        'asks': {for (final a in asks) if (_by(a.$1) == me && server.phones.values.any((p) => p.member == me && !cant.contains((a.$1, p.id)))) a.$1}.length,
        'trash': trash.length,
      };

  String? _by(String message) => server.chats.values.map((g) => g.facts[message]?.by).nonNulls.firstOrNull;
  Iterable<FakeWaiting> _for(FakePhone p) => waiting.values.where((w) => w.needs.contains(p.id) && server.chats[w.chat]!.inside.contains(p.member));

  void _drop(bool Function(FakeWaiting w) which) => waiting.removeWhere((path, w) {
        if (which(w)) trash.add(path);
        return which(w);
      });
  void _tidy() => _drop((w) => w.key != null && w.needs.isEmpty);
  void messageGone(String id) => _drop((w) => w.message == id);
  void phoneGone(String phone) {
    for (final w in waiting.values) {
      w.needs.remove(phone);
    }
    _tidy();
  }

  void remove(String print, {bool never = false}) {
    removed.add((no: rn + 1, print: print, never: never));
    _drop((w) => w.print == print);
  }

  /// 14 days went by.
  void sweep() => _drop((w) => w.key == null);
  void expire() => _drop((_) => true);

  void put(String me, String path, Uint8List bytes, {required bool again}) {
    final w = waiting[path] ?? reported.values.where((w) => w.path == path).firstOrNull;
    if (w == null || w.key != null) throw const ChatNoFile();
    if (storage.containsKey(path)) {
      if (!again) throw const ChatNoFile();
      return;
    }
    storage[path] = bytes;
  }

  Uint8List get(String me, String path) {
    final w = waiting[path];
    final may = w != null && w.key != null && server.phones.values.any((p) => p.member == me && w.needs.contains(p.id)) && server.chats[w.chat]!.inside.contains(me);
    final staff = server.people[me]!['staff'] == true && reported.values.any((w) => w.path == path);
    if (!may && !staff) throw const ChatNoFile();
    return storage[path]!;
  }

  void bin(List<String> paths) {
    for (final p in paths) {
      if (trash.remove(p)) storage.remove(p);
    }
  }

  Map<String, dynamic>? answer(String me, String fn, Map<String, dynamic> a) {
    Map<String, dynamic> no(String e, String m) => FakeChatServer.no(e, m);
    FakeWaiting? of(String message, String why) => waiting.values.where((w) => w.message == message && w.why == why).firstOrNull;
    switch (fn) {
      case 'chat_file_start':
        final fact = server.chats[a['chat']]?.facts[a['id']];
        if (fact != null) return {'ok': true, 'sent': true, 'no': fact.no, 'at': fact.at};
        if (!server.chats[a['chat']]!.inside.contains(me)) return no('not_in', 'You are not in this group any more.');
        if (server.halt(me) != null) return server.halt(me);
        if (a['kind'] == 'voice' && !voice) return no('off', 'Voice messages are turned off right now.');
        if (a['kind'] == 'file' && !on) return no('off', 'Photos and documents are turned off right now.');
        if (removed.any((r) => r.never && r.print == a['print'])) return no('removed', 'The club removed this file. It can\'t be shared.');
        final w = of(a['id'] as String, 'send') ?? FakeWaiting(ChatStore.newId(), 'send', a['id'] as String, a['chat'] as String, a['print'] as String, a['size'] as int);
        waiting[w.path] = w;
        return {'ok': true, 'path': w.path};
      case 'chat_push_file':
        for (final c in server.chats.values) {
          final f = c.facts[a['id']];
          if (f != null) return {'ok': true, 'no': f.no, 'at': f.at};
        }
        final g = server.chats[a['chat']]!, w = of(a['id'] as String, 'send');
        if (!g.inside.contains(me)) return no('not_in', 'You are not in this group any more.');
        if (server.halt(me) != null) return server.halt(me);
        if (w == null || storage[w.path]?.length != w.size + 28) return no('no_file', 'The file didn\'t arrive. Please try again.');
        w.needs = {for (final p in server.phones.values) if (g.inside.contains(p.member) && p.id != a['phone']) p.id};
        w.key = a['key'] as String;
        prints[a['id'] as String] = w.print;
        final n = server.put(g, a['id'] as String, me, a['kind'] as String, a['body'] as String,
            salt: a['salt'] as String, re: a['reply_to'] as String?, data: {...(a['more'] as Map).cast<String, dynamic>(), 'print': w.print, 'size': w.size, 'rn': rn});
        _tidy();
        return {'ok': true, 'no': n, 'at': server.now, 'rn': rn};
      case 'chat_files':
        final p = server.phones[a['phone']]!;
        return {
          'ok': true,
          'files': [for (final w in _for(p)) {'message': w.message, 'path': w.path, 'key': w.key, 'print': w.print, 'size': w.size}],
          'asks': [for (final m in {for (final x in asks) if (_by(x.$1) == me && !cant.contains((x.$1, p.id))) x.$1}) {'message': m, 'print': prints[m]}],
          'trash': trash.toList(),
        };
      case 'chat_file_ack':
        for (final w in waiting.values) {
          if ((a['messages'] as List).contains(w.message)) w.needs.remove(a['phone']);
        }
        _tidy();
        return {'ok': true};
      case 'chat_file_ask':
        final w = waiting.values.where((w) => w.message == a['message'] && w.key != null).firstOrNull;
        if (removed.any((r) => r.print == prints[a['message']])) return no('removed', 'The club removed this file.');
        if (w != null) {
          w.needs.add(a['phone'] as String);
          return {'ok': true, 'there': true};
        }
        asks.add((a['message'] as String, a['phone'] as String));
        return {'ok': true, 'there': false};
      case 'chat_file_give':
        if (a['size'] == null) {
          cant.add((a['message'] as String, a['phone'] as String));
          return {'ok': true};
        }
        _drop((w) => w.why == 'again' && w.key == null && w.message == a['message'] && storage.containsKey(w.path));
        final g = server.chats.values.firstWhere((g) => g.facts.containsKey(a['message']));
        final w = FakeWaiting(ChatStore.newId(), 'again', a['message'] as String, g.id, prints[a['message']]!, a['size'] as int);
        waiting[w.path] = w;
        return {'ok': true, 'path': w.path};
      case 'chat_file_given':
        final w = waiting.values.firstWhere((w) => w.message == a['message'] && w.why == 'again' && w.key == null);
        w
          ..key = a['key'] as String
          ..needs = {for (final x in asks) if (x.$1 == a['message']) x.$2};
        asks.removeWhere((x) => x.$1 == a['message']);
        return {'ok': true};
      case 'chat_removals':
        return {'ok': true, 'removals': [for (final r in removed) if (r.no > (a['after'] as int)) {'no': r.no, 'print': r.print}]};
      case 'chat_file_remove':
        if ((a['reason'] as String).trim().length < 3) return no('not_valid', 'Give a reason (at least 3 characters). Only staff see it.');
        remove(prints[a['message']]!, never: a['never'] as bool);
        return {'ok': true};
      case 'chat_picture':
        server.put(server.chats[a['chat']]!, a['id'] as String, me, 'system', a['quiet'] == true ? null : '${server.people[me]!['name']} changed the group\'s picture', data: {'what': 'picture', 'picture': a['picture']});
        return {'ok': true};
      case 'chat_report_file_start':
        final w = reported[a['report']] ??= FakeWaiting(ChatStore.newId(), 'report', '', '', '', a['size'] as int);
        return {'ok': true, 'path': w.path, 'done': w.key != null};
      case 'chat_report_file_done':
        reported[a['report']]!.key = a['key'] as String;
        return {'ok': true};
      case 'chat_report_file':
        final w = reported[a['report']];
        final r = server.reports.firstWhere((r) => r['id'] == a['report']);
        return w?.key == null ? no('no_file', 'The reporter\'s phone hasn\'t sent the file, or didn\'t have it.') : {'ok': true, 'path': w!.path, 'key': w.key, 'print': prints[r['message']], 'size': w.size};
    }
    return null;
  }
}

class FakeWaiting {
  FakeWaiting(this.path, this.why, this.message, this.chat, this.print, this.size);
  final String path, why, message, chat, print;
  final int size;
  String? key;
  Set<String> needs = {};
}

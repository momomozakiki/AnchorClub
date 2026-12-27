import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:anchorclub_mobile/src/chat/chat_api.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';

import 'fake_chat_files.dart';

/// A small stand-in for chat on the server (database step 023), with the same rules for numbers, waiting words and delete marks.
/// The real one is tested in supabase/tests/run_chat_tests.sh, and together with this app in test/live_chat_test.dart.
class FakeChatServer {
  final people = <String, Map<String, dynamic>>{};
  final chats = <String, FakeGroup>{};
  final phones = <String, FakePhone>{};
  bool open = true;

  /// Photos and documents (database step 028).
  late final files = FakeChatFiles(this);
  int now = DateTime(2026, 12, 26, 9).millisecondsSinceEpoch;

  void person(String id, String name, {String? registered, bool staff = false, String element = 'gold', int? card}) =>
      people[id] = {'id': id, 'name': name, 'registered': registered ?? name, 'card': card ?? people.length + 1, 'element': element, 'staff': staff};

  FakeGroup group(String id, String name, List<String> members, {String who = 'all', int colour = 0}) {
    final g = chats[id] = FakeGroup(id, name, members.first, who, colour);
    for (final m in members) {
      join(g, m);
    }
    return g;
  }

  void join(FakeGroup g, String m) {
    g.people[m] = FakePlace(ChatStore.newId(), g.last);
    for (final f in phones.values.where((f) => f.member == m)) {
      f.got[g.id] = g.last;
    }
    g.rev++;
  }

  void leave(FakeGroup g, String m, String how) {
    final p = g.people[m]!;
    p.how = how;
    p.leftNo = g.last;
    g.rev++;
    put(g, ChatStore.newId(), m, 'system', '${people[m]!['name']} ${how == 'left' ? 'left' : 'was removed'}');
  }

  int put(FakeGroup g, String id, String? by, String kind, String? body, {String? salt, String? re, Object? data, Map<String, dynamic> more = const {}}) {
    final no = ++g.last;
    g.facts[id] = (no: no, by: by, at: now);
    g.waiting[no] = {'chat': g.id, 'no': no, 'id': id, 'by': ?by, 'kind': kind, 'body': ?body, 'salt': ?salt, 're': ?re, 'data': ?data, 'at': now, ...more};
    ring(g);
    return no;
  }

  final bells = <String, StreamController<void>>{};
  void ring(FakeGroup g) {
    for (final m in g.inside) {
      bells[m]?.add(null);
    }
  }

  void delete(FakeGroup g, String id, String by) {
    if (g.gone.containsKey(id)) return;
    g.gone[id] = (no: ++g.goneNo, by: by);
    final w = g.waiting[g.facts[id]!.no];
    if (w != null) {
      w.removeWhere((k, _) => const {'body', 'salt', 're', 'data'}.contains(k));
      w['gone'] = by;
    }
    for (final e in g.waiting.values) {
      if (e['data'] case final Map<dynamic, dynamic> d when d['of'] == id) d.removeWhere((k, _) => k == 'body' || k == 'salt');
    }
    if (g.pin == id) {
      g.pin = null;
      g.rev++;
    }
    files.messageGone(id);
    ring(g);
  }

  /// Edits and the pinned message (database step 031).
  bool more = false;
  int edit(FakeGroup g, String of, String by, String body, {String? id, String salt = '00'}) =>
      put(g, id ?? ChatStore.newId(), by, 'system', null, data: {'what': 'edit', 'of': of, 'body': body, 'salt': salt});

  Map<String, dynamic> _change(String me, Map<String, dynamic> a) {
    final g = chats.values.where((g) => g.facts.containsKey(a['message'])).firstOrNull, f = g?.facts[a['message']];
    if (f == null || f.by != me) return no('not_found', 'This message can\'t be edited.');
    if (g!.facts.containsKey(a['id'])) return {'ok': true};
    if (!more) return no('off', 'Editing messages is turned off right now.');
    if (now - f.at > 15 * 60 * 1000) return no('too_late', 'A message can be edited for 15 minutes after it was sent.');
    edit(g, a['message'] as String, me, a['body'] as String, id: a['id'] as String, salt: a['salt'] as String);
    return {'ok': true};
  }

  Map<String, dynamic> _pin(String me, FakeGroup g, Map<String, dynamic> a) {
    if (g.facts.containsKey(a['id'])) return {'ok': true};
    final of = a['message'] as String?, quiet = a['quiet'] == true;
    if (quiet && of != g.pin) return {'ok': true};
    if (of != null && !more) return no('off', 'Pinning messages is turned off right now.');
    if (!quiet) {
      g.pin = of;
      g.rev++;
    }
    put(g, a['id'] as String, me, 'system', quiet ? null : '${people[me]!['name']} ${of == null ? 'took the pinned message away' : 'pinned a message'}',
        data: {'what': 'pin', if (of != null) ...{'of': of, 'by': g.facts[of]!.by, 'at': g.facts[of]!.at, 'body': a['body'], 'salt': a['salt']}});
    return {'ok': true};
  }

  void trim(FakeGroup g) {
    final got = [for (final f in phones.values) if (g.people[f.member] != null) f.got[g.id] ?? g.last];
    final low = got.isEmpty ? g.last : got.reduce((a, b) => a < b ? a : b);
    drop(g, low);
  }

  void drop(FakeGroup g, int upTo) {
    g.waiting.removeWhere((no, _) => no <= upTo);
    if (g.dropped < upTo) g.dropped = upTo;
  }

  static Map<String, dynamic> no(String error, String message) => {'ok': false, 'error': error, 'message': message};

  Map<String, dynamic> answer(String me, String fn, Map<String, dynamic> a) {
    final g = chats[a['chat']];
    switch (fn) {
      case 'chat_phone_add':
        if (!open) return no('not_allowed', 'Chat isn\'t open to you right now.');
        if (!phones.containsKey(a['phone']) && phones.values.where((f) => f.member == me).length >= 2) return {...no('two_phones', 'Chat works on two phones at most.'), 'phones': _phones(me, null)};
        final f = phones.putIfAbsent(a['phone'] as String, () => FakePhone(a['phone'] as String, me, a['phone_name'] as String, now));
        for (final g in chats.values) {
          if (g.inside.contains(me)) f.got.putIfAbsent(g.id, () => g.last);
        }
        return {'ok': true, 'phones': _phones(me, f.id)};
      case 'chat_phone_out':
        phones.remove(a['phone']);
        files.phoneGone(a['phone'] as String);
        chats.values.forEach(trim);
        return {'ok': true};
      case 'chat_push':
        for (final c in chats.values) {
          final f = c.facts[a['id']];
          if (f != null) return {'ok': true, 'no': f.no, 'at': f.at};
        }
        if (!open) return no('not_allowed', 'Chat isn\'t open to you right now.');
        if (g == null || !g.people.containsKey(me)) return no('not_found', 'This group isn\'t there any more.');
        if (!g.inside.contains(me)) return no('not_in', 'You are not in this group any more.');
        if (g.closed) return no('closed', 'This group is closed.');
        if (halt(me) != null) return halt(me)!;
        if (g.who == 'staff' && people[me]!['staff'] != true) return no('staff_only', 'Only staff can write here.');
        if (refuse != null) return no('too_fast', refuse!);
        final named = [for (final p in (a['mentions'] as List?) ?? const []) if (more && g.inside.contains(p)) {'id': p, 'name': people[p]!['name']}];
        final n = put(g, a['id'] as String, me, 'text', a['body'] as String, salt: a['salt'] as String, re: a['reply_to'] as String?, data: named.isEmpty ? null : {'mentions': named});
        return {'ok': true, 'no': n, 'at': now};
      case 'chat_ack':
        final f = phones[a['phone']];
        if (f == null || f.member != me) return no('phone_out', 'This phone was logged out.');
        _ack(f, a['got'] as List);
        return {'ok': true};
      case 'chat_pull':
        return _pull(me, a);
      case 'chat_read':
        final p = g?.people[me];
        if (p != null && (a['no'] as int) > p.read) p.read = (a['no'] as int).clamp(0, g!.last);
        return {'ok': true};
      case 'chat_seen':
        return {
          'ok': true,
          'people': [
            for (final m in g!.inside.where((m) => m != me))
              {'id': m, 'from': g.people[m]!.from, 'read': g.people[m]!.read, 'got': phones.values.where((f) => f.member == m).map((f) => f.got[g.id]).firstOrNull}
          ]
        };
      case 'chat_delete':
        for (final c in chats.values) {
          if (c.facts[a['id']]?.by == me) {
            delete(c, a['id'] as String, 'sender');
            return {'ok': true};
          }
        }
        return no('not_found', 'This message can\'t be deleted for everyone any more.');
      case 'chat_people_find':
        if (!_staff(me) && !members) return no('denied', 'You can\'t see the members right now.');
        final w = (a['words'] as String?)?.toLowerCase();
        return {
          'ok': true,
          'people': [
            for (final p in people.values)
              if (p['id'] != me && (_staff(me) || talk || p['staff'] != true) && (w == null || '${p['name']} ${p['registered']}'.toLowerCase().contains(w) || '${p['card']}' == w) && (a['element'] == null || p['element'] == a['element'])) {...p, 'chat': !away.contains(p['id'])}
          ]
        };
      case 'chat_open':
        if (chats.containsKey(a['chat'])) return {'ok': true, 'id': a['chat']};
        if (halt(me) != null) return halt(me)!;
        group(a['chat'] as String, a['name'] as String, [me, ...(a['people'] as List).cast<String>()], who: a['who'] as String, colour: a['colour'] as int);
        put(chats[a['chat']]!, ChatStore.newId(), me, 'system', '${people[me]!['name']} opened this group');
        return {'ok': true, 'id': a['chat']};
      case 'chat_edit':
        g!
          ..name = a['name'] as String
          ..who = a['who'] as String
          ..colour = a['colour'] as int
          ..rev += 1;
        put(g, ChatStore.newId(), me, 'system', 'The group was changed');
        return {'ok': true};
      case 'chat_add':
        for (final m in (a['people'] as List).cast<String>()) {
          join(g!, m);
          put(g, ChatStore.newId(), me, 'system', '${people[me]!['name']} added ${people[m]!['name']}');
        }
        return {'ok': true, 'added': (a['people'] as List).length};
      case 'chat_remove':
        leave(g!, a['person'] as String, 'removed');
        return {'ok': true};
      case 'chat_leave':
        leave(g!, me, 'left');
        if (!g.isGroup) g.closed = true;
        return {'ok': true};
      case 'chat_undo':
        final p = g!.people[me]!;
        p.how = null;
        g.rev++;
        put(g, ChatStore.newId(), me, 'system', '${people[me]!['name']} is back');
        return {'ok': true};
      case 'chat_hand_over':
        g!
          ..owner = a['person'] as String
          ..rev += 1;
        return {'ok': true};
      case 'chat_close':
        g!
          ..closed = a['shut'] as bool
          ..rev += 1;
        put(g, ChatStore.newId(), me, 'system', '${people[me]!['name']} ${g.closed ? 'closed this group' : 'opened this group again'}');
        return {'ok': true};
    }
    return files.answer(me, fn, a) ?? _careAnswer(me, fn, a) ?? no('not_ready', 'Not in the stand-in: $fn');
  }

  // Care and control (database step 024), as far as the screens need it.
  bool paused = false;
  final stops = <String, String>{};
  Map<String, dynamic>? rules;
  final agreed = <String>{};
  final blocks = <String, Set<String>>{};
  String? contact;

  /// Alerts (database step 025): on, with a sender; and the phones' addresses.
  bool alertsOn = false;
  final addresses = <String, String>{};
  final reports = <Map<String, dynamic>>[];

  Map<String, dynamic>? halt(String me) => paused
      ? no('paused', 'Chat is paused by the club.')
      : stops.containsKey(me)
          ? no('stopped', 'The club stopped you from writing in chat.')
          : rules != null && !agreed.contains(me)
              ? no('rules', 'Read the chat rules before you write.')
              : null;

  Map<String, dynamic> care(String me) {
    final h = halt(me);
    return {
      'paused': paused, 'contact': contact, 'halt': h == null || h['error'] == 'rules' ? null : h['message'], 'rules': agreed.contains(me) ? null : rules, //
      'blocked': [for (final b in blocks[me] ?? const <String>{}) {'id': b, 'name': people[b]!['name']}],
      'files': files.care(me),
      'more': {'edit': more, 'mention': more, 'pin': more},
      'talk': {'on': talk, 'members': members, 'may': talk && _staff(me) || members && (talk || !_staff(me)), 'wipe': [...?wipes[me]]},
      'reports': people[me]!['staff'] == true ? reports.where((r) => r['closed'] == null).length : null,
    };
  }

  /// The club chat and one to one (database step 030), and the chats that go from somebody's phones.
  bool talk = false;

  /// Members write to each other (step 033).
  bool members = false;
  bool _staff(String who) => people[who]!['staff'] == true;

  /// People who never opened chat: nothing can reach them (step 033).
  final away = <String>{};
  final wipes = <String, Set<String>>{};

  void notStaff(String who) {
    people[who]!['staff'] = false;
    for (final g in chats.values.where((g) => g.sort == 'club' && g.withId != who && g.people.containsKey(who))) {
      g.people.remove(who);
      g.rev++;
      wipes.putIfAbsent(who, () => {}).add(g.id);
      for (final f in phones.values.where((f) => f.member == who)) {
        f.got.remove(g.id);
      }
    }
  }

  Map<String, dynamic> _talk(String me, String fn, Map<String, dynamic> a) {
    final club = fn == 'chat_club', who = club ? me : a['person'] as String;
    if (!(club || _staff(me) || _staff(who) ? talk : members)) return no('off', 'Writing to the club is turned off right now.');
    if (halt(me) != null) return halt(me)!;
    if (away.contains(who)) return no('not_on_chat', '${people[who]!['name']} isn\'t on chat right now.');
    final old = chats.values.where((g) => club ? g.sort == 'club' && g.withId == me : g.sort == 'direct' && {g.withId, g.openedBy}.containsAll({me, who})).firstOrNull;
    if (old != null) return {'ok': true, 'id': old.id};
    final staff = [for (final p in people.values) if (p['staff'] == true && p['id'] != me) p['id'] as String];
    final g = group(a['chat'] as String, club ? 'Club chat' : 'One to one', [me, if (club) ...staff else who])
      ..sort = club ? 'club' : 'direct'
      ..withId = who
      ..openedBy = club ? null : me;
    put(g, ChatStore.newId(), me, 'system', club ? 'Everybody on the club\'s staff can read this chat and answer in it' : '${people[me]!['name']} started this chat');
    return {'ok': true, 'id': g.id};
  }

  Map<String, dynamic>? _careAnswer(String me, String fn, Map<String, dynamic> a) {
    final r = reports.where((r) => r['id'] == a['id']).firstOrNull;
    switch (fn) {
      case 'chat_change':
        return _change(me, a);
      case 'chat_pin':
        return _pin(me, chats[a['chat']]!, a);
      case 'chat_club' || 'chat_direct':
        return _talk(me, fn, a);
      case 'chat_agree':
        agreed.add(me);
      case 'chat_block':
        final b = blocks.putIfAbsent(me, () => {});
        a['hide'] == true ? b.add(a['person'] as String) : b.remove(a['person']);
      case 'chat_alert_set':
        addresses.removeWhere((p, x) => p == a['phone'] || x == a['address']);
        if (a['address'] != null) addresses[a['phone'] as String] = a['address'] as String;
        return {'ok': true, 'on': alertsOn};
      case 'chat_pause':
        paused = a['shut'] as bool;
      case 'chat_stop':
        stops[a['person'] as String] = a['reason'] as String;
      case 'chat_message_remove':
        for (final g in chats.values) {
          if (g.facts.containsKey(a['id'])) delete(g, a['id'] as String, 'staff');
        }
        for (final r in reports.where((r) => r['message'] == a['id'])) {
          r['gone'] = true;
        }
      case 'chat_report':
        if (r != null) break;
        final g = chats[a['chat']]!, about = people[g.facts[a['message']]!.by]!;
        reports.add({
          'id': a['id'], 'at': now, 'chat': g.name, 'reason': a['reason'], 'note': a['note'] == '' ? null : a['note'], 'message': a['message'], 'person': about['id'], 'shown': about['name'], //
          'registered': about['registered'], 'card': about['card'], 'closed': null, 'gone': false, 'may_name': true, 'by': me, 'late': false,
          'items': [
            for (final i in (a['items'] as List).cast<Map<String, dynamic>>())
              {'id': i['id'], 'body': i['body'], if (i['type'] != null) ...{'kind': '${i['type']}'.startsWith('audio/') ? 'voice' : 'file', 'type': i['type'], 'name': i['name']}, 'by': g.facts[i['id']]!.by, 'at': g.facts[i['id']]!.at, 'match': i['salt'] == '00', 'shown': people[g.facts[i['id']]!.by]!['name']}
          ],
        });
      case 'chat_reports_list':
        return {'ok': true, 'reports': reports.where((r) => r['closed'] == null).toList()};
      case 'chat_report_open':
        return {...r!, 'ok': true, 'stopped': stops.containsKey(r['person']) ? {'until': null, 'reason': ''} : null};
      case 'chat_report_name':
        return {'ok': true, 'name': people[r!['by']]!['registered'], 'card': people[r['by']]!['card']};
      case 'chat_report_close':
        if ((a['outcome'] as String).trim().length < 3) return no('not_valid', 'Write in a few words what was done.');
        r!['closed'] = now;
      default:
        return null;
    }
    return {'ok': true};
  }

  /// Every message is refused with these words.
  String? refuse;

  List<Map<String, dynamic>> _phones(String me, String? mine) =>
      [for (final f in phones.values.where((f) => f.member == me)) {'id': f.id, 'name': f.name, 'this': f.id == mine, 'added': f.added, 'seen': now}];

  void _ack(FakePhone f, List got) {
    for (final e in got.cast<Map>()) {
      final g = chats[e['chat']];
      if (g == null || g.people[f.member]?.stay != e['stay']) continue;
      final n = (e['no'] as int).clamp(0, g.last);
      if (n > (f.got[g.id] ?? 0)) f.got[g.id] = n;
      trim(g);
    }
  }

  Map<String, dynamic> _pull(String me, Map<String, dynamic> a) {
    final f = phones[a['phone']];
    if (f == null || f.member != me) return no('phone_out', 'This phone was logged out.');
    final have = {for (final h in (a['have'] as List).cast<Map>()) h['chat']: h};
    if (open) _ack(f, a['have'] as List);
    final list = <Map<String, dynamic>>[], events = <Map<String, dynamic>>[], gone = <Map<String, dynamic>>[];
    for (final g in chats.values) {
      final p = g.people[me];
      if (p == null) continue;
      final h = have[g.id];
      final from = h != null && h['stay'] == p.stay ? (h['no'] as int).clamp(p.from, g.last) : f.got[g.id] ?? p.from;
      final last = p.how == null ? g.last : p.leftNo!;
      list.add({
        'id': g.id, 'stay': p.stay, 'state': p.how ?? (g.closed ? 'closed' : 'open'), 'last': last, 'read': p.read, 'from': from,
        'missing': p.how == null && from < g.dropped, 'gone': h?['gone'] ?? g.goneNo, 'undo': p.how == 'left' ? now + 86400000 : null, //
        if (p.how == null && open && h?['rev'] != g.rev) 'info': {if (talk || members || !g.isGroup) ...{'sort': g.sort, 'with': g.withId}, if (more) 'pin': g.pin, 'name': g.sort == 'group' ? g.name : g.sort == 'club' && g.withId == me ? 'The club' : people[g.withId == me ? g.openedBy : g.withId]!['name'], 'colour': g.colour, 'who': g.who, 'owner': g.owner, 'rev': g.rev, 'people': [for (final m in g.inside) people[m]]},
      });
      if (open && p.how == null) events.addAll(g.waiting.entries.where((w) => w.key > from).map((w) => w.value));
      gone.addAll([for (final x in g.gone.entries) if (x.value.no > (h?['gone'] as int? ?? g.goneNo) && g.facts[x.key]!.no <= last) {'chat': g.id, 'id': x.key, 'gone': x.value.no, 'by': x.value.by}]);
    }
    final page = {'ok': true, 'open': open, 'chats': list, 'events': events.take(pageSize).toList(), 'gone': gone, 'more': events.length > pageSize, 'phones': _phones(me, f.id), 'at': now, 'care': open ? care(me) : null};
    return jsonDecode(jsonEncode(page)) as Map<String, dynamic>;
  }

  int pageSize = 100;
}

class FakeGroup {
  FakeGroup(this.id, this.name, this.owner, this.who, this.colour);
  final String id;
  String name, owner, who;
  int colour, last = 0, dropped = 0, goneNo = 0, rev = 1;
  bool closed = false;
  String sort = 'group';
  String? withId, openedBy, pin;
  final people = <String, FakePlace>{};
  final facts = <String, ({int no, String? by, int at})>{};
  final waiting = <int, Map<String, dynamic>>{};
  final gone = <String, ({int no, String by})>{};
  bool get isGroup => sort == 'group';
  List<String> get inside => [for (final p in people.entries) if (p.value.how == null) p.key];
}

class FakePlace {
  FakePlace(this.stay, this.from) : read = from;
  final String stay;
  final int from;
  int read;
  String? how;
  int? leftNo;
}

class FakePhone {
  FakePhone(this.id, this.member, this.name, this.added);
  final String id, member, name;
  final int added;
  final got = <String, int>{};
}

/// One member's connection to the stand-in.
class FakeChatApi implements ChatApi {
  FakeChatApi(this.server, this.me);
  final FakeChatServer server;
  final String me;
  bool offline = false;
  final calls = <String>[];

  void _count(String function) {
    calls.add(function);
    // Without a real wait such a loop would also keep the test's time limit from working.
    if (calls.length > 5000) throw StateError('The app asks the server without end: ${calls.skip(4990).join(', ')}');
  }

  /// What each message was sent with.
  final said = <Map<String, dynamic>>[];

  /// Called before each call. It may throw: 'before' the server has it, or 'after' (the answer is lost).
  void Function(String when, String fn)? trouble;

  /// Answers wait for it.
  Completer<void>? slow;

  @override
  Future<Map<String, dynamic>> call(String function, [Map<String, dynamic> args = const {}]) async {
    _count(function);
    if (function == 'chat_push') said.add(args);
    if (offline) throw const ChatOffline();
    trouble?.call('before', function);
    final r = server.answer(me, function, jsonDecode(jsonEncode(args)) as Map<String, dynamic>);
    trouble?.call('after', function);
    await slow?.future;
    return jsonDecode(jsonEncode(r)) as Map<String, dynamic>;
  }

  Future<T> _file<T>(String fn, T Function() act) async {
    _count(fn);
    if (offline) throw const ChatOffline();
    trouble?.call('before', fn);
    final r = act();
    trouble?.call('after', fn);
    return r;
  }

  @override
  Future<void> putFile(String path, Uint8List bytes, {bool again = true}) => _file('putFile', () => server.files.put(me, path, bytes, again: again));
  @override
  Future<Uint8List> getFile(String path) => _file('getFile', () => server.files.get(me, path));
  @override
  Future<void> binFiles(List<String> paths) => _file('binFiles', () => server.files.bin(paths));

  @override
  Stream<void> rings(String member) => (server.bells[member] ??= StreamController<void>.broadcast()).stream;
}

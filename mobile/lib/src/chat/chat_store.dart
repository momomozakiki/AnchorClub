import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import 'adts.dart';
import 'file_kinds.dart';

/// The home of the chats on this phone: an encrypted SQLite file (docs/chat.md section 5, docs/chat-phone.md).
///
/// The server drops a message once this phone says that it has it, so nothing here may be lost or doubled:
/// * P1 A page that came in, and my own Send and Delete, go into the journal first, then into the database.
/// * P2 One act is one transaction.
/// * P3 The server is told only after that.
/// * P8 A deleted message keeps its row, so an event that comes twice can't bring it back.
/// Files stand in the folder files/, one copy each, named by their print (SHA-256). A message only points to one:
/// * P1 The file is in the folder before the journal and the database say so.
/// * P5 A file goes in three steps, so that a stop in between is finished at the next start.
/// * P6 What the club removed has a number, and each message knows the number it was sent after.
/// Everything here is synchronous, and only one [ChatStore] is open for an account.
class ChatStore {
  ChatStore._(this.dir, this._key, this.me, this.steps, this._now, this._onStep);

  final Directory dir;
  final String _key;

  /// The member whose chats these are.
  final String me;
  final List<String> steps;
  final DateTime Function() _now;

  /// Tests stop the app at every one of these.
  final void Function(String step)? _onStep;
  late Database _db;
  late Database _journal;

  /// How often the database had to be put back from its safety copy.
  int rebuilt = 0;

  /// One entry for each version of the database. Never change one that was released: add the next.
  static const versions = [
    '''
create table meta(k text primary key, v text) without rowid;
create table chats(id text primary key, name text not null default '', colour integer not null default 0, who text not null default 'all', owner text,
  stay text, state text not null default 'open', after_no integer not null default 0, gone_after integer not null default 0,
  last_no integer not null default 0, read_no integer not null default 0, read_told integer not null default 0, rev integer, undo_until integer) without rowid;
create table people(id text primary key, name text not null, registered text, card integer, element text, staff integer not null default 0, former integer not null default 0) without rowid;
create table chat_people(chat_id text not null, person_id text not null, place integer not null, shown text not null, primary key(chat_id, person_id)) without rowid;
create table messages(id text primary key, chat_id text not null, no integer, pos real not null, sender text, kind text not null, body text, data text, salt text,
  reply_to text, at integer not null, state text not null check(state in ('waiting', 'sent', 'got', 'refused')), why text,
  gone_at integer, gone_by text, hidden_at integer, unique(chat_id, no)) without rowid;
create index messages_place on messages(chat_id, pos);
create table outbox(id text primary key, created_at integer not null) without rowid;
create table to_delete(id text primary key) without rowid;
create table blocked(id text primary key) without rowid;
''',
    // 2: files (stage 18). Messages with a file that version 1 kept without understanding them get their pointer now.
    '''
create table files(print text primary key, size integer not null, type text not null,
  state text not null check(state in ('here', 'waiting', 'asked', 'missing', 'erasing', 'removing', 'removed')), saved_at integer) without rowid;
create table file_links(message_id text primary key references messages(id) on delete cascade, print text not null references files(print), rn integer) without rowid;
create index file_links_print on file_links(print);
create table source_prints(source text primary key, print text not null) without rowid;
create table removals(no integer primary key, print text not null) without rowid;
create index removals_print on removals(print);
create table uploads(id text primary key references messages(id) on delete cascade, key text not null, up integer not null default 0) without rowid;
create table file_tell(id text primary key) without rowid;
alter table chats add column picture blob;
insert or ignore into files(print, size, type, state) select data ->> 'print', data ->> 'size', data ->> 'type', 'waiting' from messages
  where kind = 'file' and gone_at is null and hidden_at is null and json_valid(data) and data ->> 'print' is not null and data ->> 'size' is not null and data ->> 'type' is not null;
insert or ignore into file_links(message_id, print, rn) select m.id, f.print, ifnull(m.data ->> 'rn', 0) from messages m join files f on f.print = m.data ->> 'print' where m.kind = 'file' and json_valid(m.data);
''',
    // 3: voice messages (stage 19). The same for those that version 2 kept, and a mark for what was listened to on this phone.
    '''
alter table messages add column played_at integer;
insert or ignore into files(print, size, type, state) select data ->> 'print', data ->> 'size', data ->> 'type', 'waiting' from messages
  where kind = 'voice' and gone_at is null and hidden_at is null and json_valid(data) and data ->> 'print' is not null and data ->> 'size' is not null and data ->> 'type' is not null;
insert or ignore into file_links(message_id, print, rn) select m.id, f.print, ifnull(m.data ->> 'rn', 0) from messages m join files f on f.print = m.data ->> 'print' where m.kind = 'voice' and json_valid(m.data);
''',
    // 4: the club chat and one to one (stage 20).
    "alter table chats add column sort text not null default 'group'; alter table chats add column with_id text",
    // 5: edits and the pinned message (stage 21). first_body: what a message said before it was edited, only for a report.
    'alter table messages add column edited_no integer; alter table messages add column first_body text; alter table messages add column first_salt text; '
        'alter table chats add column pin_id text; alter table chats add column pin text',
  ];

  static const wipeAfter = Duration(days: 7);

  /// What an edited message said first is only there for a report.
  static const firstWordsStay = Duration(days: 30);

  /// Opens the store in [dir], or makes it. [key]: 64 hex digits from the phone's key store.
  /// Throws [ChatStoreTooNew] when a newer app wrote it, and [ChatStoreLocked] when the key is not the right one.
  static ChatStore open(Directory dir, String key, String me,
      {List<String> steps = versions, DateTime Function() now = DateTime.now, void Function(String step)? onStep}) {
    dir.createSync(recursive: true);
    final s = ChatStore._(dir, key, me, steps, now, onStep);
    try {
      s._start();
      return s;
    } catch (_) {
      // Nobody gets this store, so nobody else can close it. The mark stays: the next start looks closely.
      s._disconnectAll();
      rethrow;
    }
  }

  void _start() {
    _openJournal();
    try {
      _db = _connect('chat.db');
      if (File(_path('open')).existsSync() && _db.select('pragma quick_check').first.values.first != 'ok') throw const _Damaged();
      _upgrade();
      _replay();
    } on Object catch (e) {
      if (!_damage(e)) rethrow;
      _rebuild();
    }
    File(_path('open')).writeAsStringSync('');
    _db.execute('insert or ignore into meta values(?, ?)', ['phone', newId()]);
    _tidy();
    if (steps.length > 1) _checkFiles();
    _checkDrafts();
  }

  void close() {
    _disconnectAll();
    final mark = File(_path('open'));
    if (mark.existsSync()) mark.deleteSync();
  }

  String _path(String name) => '${dir.path}/$name';
  void _step(String name) => _onStep?.call(name);
  int get _ms => _now().millisecondsSinceEpoch;

  /// The files that are open now, by name.
  final _connections = <String, Database>{};

  Database _connect(String name) {
    final db = _connections[name] = sqlite3.open(_path(name));
    try {
      db.execute("pragma key = 'raw:$_key'");
      // Full: with less, a message can vanish after a power cut, and the server has dropped it already.
      db.execute('pragma journal_mode = wal; pragma synchronous = full; pragma foreign_keys = on; pragma secure_delete = on');
      db.select('select count(*) from sqlite_schema');
      return db;
    } catch (_) {
      _disconnect(name);
      rethrow;
    }
  }

  void _disconnect(String name) => _connections.remove(name)?.close();
  void _disconnectAll() => _connections.keys.toList().forEach(_disconnect);

  void _openJournal() {
    try {
      _journal = _connect('journal.db');
      _journal.execute('create table if not exists lines(n integer primary key, kind text not null, body text not null, at integer not null)');
    } on Object catch (e) {
      if (!_damage(e)) rethrow;
      // It only helps after damage to the other file, so a new one is fine. With a wrong key both don't open.
      if (File(_path('chat.db')).existsSync() && !_opens('chat.db') && !_opens('copy.db')) throw const ChatStoreLocked();
      _remove('journal.db');
      _openJournal();
    }
  }

  bool _opens(String name) {
    if (!File(_path(name)).existsSync()) return false;
    try {
      _connect(name);
      _disconnect(name);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Closed first: the damaged file must not stay open behind the one that takes its place, and Windows doesn't delete an open file.
  void _remove(String name) {
    _disconnect(name);
    for (final end in ['', '-wal', '-shm']) {
      final f = File(_path('$name$end'));
      if (f.existsSync()) f.deleteSync();
    }
  }

  static bool _damage(Object e) => e is _Damaged || e is SqliteException && const {11, 26}.contains(e.resultCode); // corrupt, not a database

  T _act<T>(T Function() body, [int? line]) {
    _db.execute('begin immediate');
    try {
      final r = body();
      if (line != null) _db.execute("insert into meta values('line', ?) on conflict(k) do update set v = excluded.v", ['$line']);
      _step('end of the transaction');
      _db.execute('commit');
      _step('saved');
      return r;
    } catch (_) {
      if (!_db.autocommit) _db.execute('rollback');
      rethrow;
    }
  }

  // ---------- versions

  void _upgrade() {
    var have = _db.userVersion;
    if (have > steps.length) throw const ChatStoreTooNew();
    if (have > 0 && have < steps.length) _copy(emptyJournal: false);
    while (have < steps.length) {
      _act(() {
        _db.execute(steps[have]);
        _step('version ${have + 1} made');
        _db.userVersion = have + 1; // in the same transaction, or a stop here does the step twice
      });
      have++;
    }
  }

  // ---------- the safety copy

  /// At most once a day: a fresh copy, then the journal starts again. Without space the old copy and the journal stay.
  void copyIfDue() {
    final last = int.tryParse(_meta('copied') ?? '') ?? 0;
    if (_ms - last < const Duration(days: 1).inMilliseconds && note('copy now') == null) return;
    try {
      _db.execute("delete from meta where k = 'note.copy now'");
      _db.execute("insert into meta values('copied', ?) on conflict(k) do update set v = excluded.v", ['$_ms']);
      _copy(emptyJournal: true);
    } on SqliteException {
      // no space: tomorrow again
    } on FileSystemException {
      // the same
    }
  }

  void _copy({required bool emptyJournal}) {
    final half = File(_path('copy.half'));
    if (half.existsSync()) half.deleteSync();
    _db.execute('vacuum into ?', [half.path]);
    _step('copy made');
    half.renameSync(_path('copy.db'));
    _step('copy in place');
    if (emptyJournal) _journal.execute('delete from lines');
  }

  void _rebuild() {
    rebuilt++;
    _remove('chat.db');
    final copy = File(_path('copy.db'));
    if (copy.existsSync()) copy.copySync(_path('chat.db'));
    try {
      _db = _connect('chat.db');
      _upgrade();
    } on Object catch (e) {
      if (!_damage(e)) rethrow;
      _remove('chat.db');
      _db = _connect('chat.db');
      _upgrade();
    }
    _replay();
  }

  // ---------- the journal

  int get _applied => int.parse(_meta('line') ?? '0');

  /// Writes one line and returns its number, which the database notes when it has done what the line says.
  int _write(String kind, Object body) {
    final last = _journal.select('select max(n) as n from lines').first['n'] as int? ?? 0;
    final n = max(last, _applied) + 1;
    _journal.execute('insert into lines values(?, ?, ?, ?)', [n, kind, jsonEncode(body), _ms]);
    _step('journal written');
    return n;
  }

  /// Does what the journal has and the database hasn't: the last line when the app stopped between the two (Send was pressed, so it
  /// counts), and everything since the safety copy after a rebuild.
  void _replay() {
    final List<Row> lines;
    try {
      lines = _journal.select('select * from lines where n > ? order by n', [_applied]);
    } on SqliteException {
      return;
    }
    for (final l in lines) {
      final n = l['n'] as int, at = l['at'] as int;
      final body = jsonDecode(l['body'] as String) as Map<String, dynamic>;
      switch (l['kind']) {
        case 'page':
          _act(() => _apply(body, at), n);
        case 'send':
          _send(body, n);
        case 'removals':
          _removals((body['list'] as List).cast<Map<String, dynamic>>(), n);
        case 'again':
          _again(body['id'] as String, at, n);
        case 'hide':
          _hide(body['id'] as String, at, n);
        case 'refused':
          _refused(body['id'] as String, body['why'] as String, n);
      }
    }
  }

  // ---------- receiving

  /// Saves one answer of chat_pull. Afterwards, and not before, the server may be told ([numbers]).
  void savePage(Map<String, dynamic> page) {
    final news = (page['events'] as List).isNotEmpty || (page['gone'] as List).isNotEmpty;
    final line = news ? _write('page', page) : null;
    _act(() => _apply(page, _ms), line);
  }

  void _apply(Map<String, dynamic> page, int now) {
    final chats = (page['chats'] as List).cast<Map<String, dynamic>>();
    for (final c in chats) {
      final id = c['id'] as String, from = c['from'] as int;
      final old = _db.select('select stay, after_no from chats where id = ?', [id]).firstOrNull;
      _db.execute(
          'insert into chats(id, stay, state, after_no, gone_after, last_no, read_no, read_told, undo_until) values(?, ?, ?, ?, ?, ?, ?, ?, ?) '
          'on conflict(id) do update set stay = excluded.stay, state = excluded.state, last_no = excluded.last_no, read_no = max(read_no, excluded.read_no), '
          'read_told = max(read_told, excluded.read_told), undo_until = excluded.undo_until, after_no = case when stay is excluded.stay then after_no else excluded.after_no end',
          [id, c['stay'], c['state'], from, c['gone'], c['last'], c['read'], c['read'], c['undo']]);
      // Words this phone hasn't had are gone from the server. Shown once, where they would have been.
      if (c['missing'] == true && old != null) {
        _db.execute("insert or ignore into messages(id, chat_id, pos, kind, at, state) values(?, ?, ?, 'gap', ?, 'got')", ['gap:$id:$from', id, from + .5, now]);
      }
      final info = c['info'] as Map<String, dynamic>?;
      if (info != null) _info(id, info, now, from);
      _step('one group saved');
    }
    if (page['open'] == true) {
      // The server doesn't know it any more: closed for more than 30 days. The messages stay here.
      final known = {for (final c in chats) c['id']};
      for (final r in _db.select("select id from chats where state <> 'over'")) {
        if (!known.contains(r['id'])) _db.execute("update chats set state = 'over' where id = ?", [r['id']]);
      }
    }
    for (final e in (page['events'] as List).cast<Map<String, dynamic>>()) {
      _event(e, now);
      _step('one message saved');
    }
    for (final g in (page['gone'] as List).cast<Map<String, dynamic>>()) {
      _db.execute('update messages set gone_at = ?, gone_by = ? where id = ? and gone_at is null', [now, g['by'], g['id']]);
      _db.execute('update chats set gone_after = max(gone_after, ?) where id = ?', [g['gone'], g['chat']]);
    }
    if (page['open'] == true && page['more'] != true) {
      // Numbers without words, like a line that was dropped, must not be asked for again and again.
      for (final c in chats) {
        if (c['state'] == 'open' || c['state'] == 'closed') _db.execute('update chats set after_no = max(after_no, ?) where id = ?', [c['last'], c['id']]);
      }
    }
  }

  void _info(String id, Map<String, dynamic> info, int now, int last) {
    // Each group has its own list, so each one gets the line, also when the first group has saved the new name already.
    final before = {for (final r in _db.select('select person_id, shown from chat_people where chat_id = ?', [id])) r['person_id']: r['shown']};
    _db.execute('update chats set name = ?, colour = ?, who = ?, owner = ?, rev = ? where id = ?', [info['name'], info['colour'], info['who'], info['owner'], info['rev'], id]);
    if (info['sort'] case final sort?) _db.execute('update chats set sort = ?, with_id = ? where id = ?', [sort, info['with'], id]); // from step 030 on
    if (info.containsKey('pin')) _db.execute('update chats set pin_id = ? where id = ?', [info['pin'], id]); // from step 031 on
    _db.execute('delete from chat_people where chat_id = ?', [id]);
    var place = 0;
    for (final p in (info['people'] as List).cast<Map<String, dynamic>>()) {
      _db.execute(
          'insert into people(id, name, registered, card, element, staff) values(?, ?, ?, ?, ?, ?) on conflict(id) do update set '
          'name = excluded.name, registered = excluded.registered, card = excluded.card, element = excluded.element, staff = excluded.staff, former = 0',
          [p['id'], p['name'], p['registered'], p['card'], p['element'], p['staff'] == true ? 1 : 0]);
      _db.execute('insert into chat_people values(?, ?, ?, ?)', [id, p['id'], place++, p['name']]);
      // A new name gets a line in the group, or somebody could turn into another person overnight (section 11, posing).
      if (before[p['id']] case final String was when was != p['name']) {
        _db.execute("insert or ignore into messages(id, chat_id, pos, kind, body, at, state) select ?, ?, max(ifnull(max(pos), 0), ?) + .001, 'system', ?, ?, 'got' from messages where chat_id = ? and pos < ?",
            ['name:$id:${p['id']}:${info['rev']}', id, last, '$was is called ${p['name']} now', now, id, _lastPlace]);
      }
    }
  }

  void _event(Map<String, dynamic> e, int now) {
    final id = e['id'] as String, chat = e['chat'] as String, no = e['no'] as int;
    if (e['kind'] == 'system' && e['data'] is Map && (e['data'] as Map)['what'] == 'edit') {
      _edit(e, (e['data'] as Map).cast<String, dynamic>());
      _db.execute('update chats set after_no = max(after_no, ?), last_no = max(last_no, ?) where id = ?', [no, no, chat]);
      return;
    }
    final known = _db.select('select state, hidden_at from messages where id = ?', [id]).firstOrNull;
    // A kind this version doesn't know is kept as it came, and shown as "Update the app to see this" (roadmap, item 37).
    // Never two with one number, or nothing more could be saved: a server put back from its own backup gives numbers again.
    _db.execute('update messages set no = null where chat_id = ? and no = ? and id <> ?', [chat, no, id]);
    _db.execute(
        'insert into messages(id, chat_id, no, pos, sender, kind, body, data, salt, reply_to, at, state) values(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
        "on conflict(id) do update set no = excluded.no, pos = excluded.pos, at = excluded.at, why = null, state = case when state in ('waiting', 'refused') then 'sent' else state end",
        [id, chat, no, no, e['by'], e['kind'], e['body'], _data(e), e['salt'], e['re'], e['at'], 'got']);
    if (e['gone'] != null) _db.execute('update messages set gone_at = ?, gone_by = ? where id = ? and gone_at is null', [now, e['gone'], id]);
    _db.execute('delete from outbox where id = ?', [id]);
    if (fileKinds.contains(e['kind']) && e['data'] is Map && e['gone'] == null) _pointer(id, (e['data'] as Map).cast<String, dynamic>(), known?['hidden_at'] != null);
    // "Do not send" was pressed while it was on its way, and it arrived all the same: take it back from everybody.
    if (known != null && known['hidden_at'] != null && known['state'] == 'waiting') _db.execute('insert or ignore into to_delete values(?)', [id]);
    _db.execute('update chats set after_no = max(after_no, ?), last_no = max(last_no, ?) where id = ?', [no, no, chat]);
    if (e['kind'] == 'system' && e['data'] is Map && (e['data'] as Map)['what'] == 'former') {
      _db.execute("insert into people(id, name, former) values(?, 'Former member', 1) on conflict(id) do update set name = 'Former member', registered = null, card = null, element = null, staff = 0, former = 1",
          [(e['data'] as Map)['who']]);
    }
    if (e['kind'] == 'system' && e['data'] is Map && (e['data'] as Map)['what'] == 'picture') _picture(id, chat, (e['data'] as Map).cast<String, dynamic>(), now);
    if (e['kind'] == 'system' && e['data'] is Map && (e['data'] as Map)['what'] == 'pin') _pin(id, chat, (e['data'] as Map).cast<String, dynamic>(), now);
  }

  /// New words for a message, by who wrote it (step 031). It isn't a line of its own. The first words stay, unseen, for a report. Edits come in
  /// the order of their numbers; one that comes again, like from the journal, changes nothing.
  void _edit(Map<String, dynamic> e, Map<String, dynamic> d) {
    if (d['of'] is! String || d['body'] is! String || d['salt'] is! String) return; // the message was deleted while the edit waited
    _db.execute(
        "update messages set first_body = ifnull(first_body, body), first_salt = ifnull(first_salt, salt), body = ?1, salt = ?2, edited_no = ?3 "
        "where id = ?4 and sender = ?5 and kind = 'text' and gone_at is null and body is not null and ifnull(edited_no, 0) < ?3",
        [d['body'], d['salt'], e['no'], d['of'], e['by']]);
    _db.execute("update chats set pin = json_set(pin, '\$.body', ?, '\$.salt', ?) where id = ? and pin ->> 'of' = ? and pin ->> 'by' = ?", [d['body'], d['salt'], e['chat'], d['of'], e['by']]);
  }

  /// The words of the pinned message, for phones that never had it. Which one is pinned comes with the group ([_info]).
  /// The quiet one, for people who were just added, shows no line.
  void _pin(String id, String chat, Map<String, dynamic> d, int now) {
    if (d['of'] is String && d['body'] is String) _db.execute('update chats set pin = ? where id = ?', [jsonEncode({for (final k in const ['of', 'by', 'at', 'body', 'salt']) k: d[k]}), chat]);
    _db.execute("update messages set data = '{\"what\":\"pin\"}', hidden_at = case when body is null then ? else hidden_at end where id = ?", [now, id]);
  }

  /// The pinned message, or null. As it stands on this phone, so an edit shows and one that was deleted doesn't.
  ({String id, String? by, String words, String? salt, int at})? pinned(String chat) {
    final r = _db.select('select pin_id, pin from chats where id = ?', [chat]).firstOrNull;
    final id = r?['pin_id'] as String?;
    if (id == null) return null;
    final m = message(id);
    if (m != null) {
      if (m.goneBy != null) return null;
      if (m.body case final words?) return (id: id, by: m.sender, words: words, salt: m.salt, at: m.at);
    }
    final kept = r!['pin'] == null ? null : jsonDecode(r['pin'] as String) as Map<String, dynamic>;
    return kept?['of'] != id ? null : (id: id, by: kept!['by'] as String?, words: '${kept['body']}', salt: kept['salt'] as String?, at: (kept['at'] as num?)?.toInt() ?? 0);
  }

  /// A group's picture is on the phones only. It is kept with the group and not in the line, and the quiet one, for people who were just added, shows no line.
  void _picture(String id, String chat, Map<String, dynamic> d, int now) {
    Uint8List? picture;
    try {
      picture = d['picture'] is String ? base64.decode(d['picture'] as String) : null;
    } on FormatException {
      return;
    }
    _db.execute('update chats set picture = ? where id = ?', [picture, chat]);
    _db.execute("update messages set data = '{\"what\":\"picture\"}', hidden_at = case when body is null then ? else hidden_at end where id = ?", [now, id]);
  }

  /// Chats that go from this phone, words, files and safety copy: somebody isn't on the club's staff any more (step 030). A file that is in
  /// another chat too stays. The server names them with every pull, so a phone that was away, or was put back from its copy, does it then.
  void wipeChats(List<String> ids) {
    final here = [for (final id in ids) if (_db.select('select 1 from chats where id = ?', [id]).isNotEmpty) id];
    if (here.isEmpty) return;
    final list = jsonEncode(here);
    _act(() {
      _db.execute("""update files set state = 'erasing' where state = 'here' and print in (select l.print from file_links l join messages m on m.id = l.message_id where m.chat_id in (select value from json_each(?1)))
  and print not in (select l.print from file_links l join messages m on m.id = l.message_id where m.chat_id not in (select value from json_each(?1)))""", [list]);
      for (final t in ['outbox', 'to_delete', 'file_tell']) {
        _db.execute('delete from $t where id in (select id from messages where chat_id in (select value from json_each(?)))', [list]);
      }
      _db.execute('delete from messages where chat_id in (select value from json_each(?))', [list]);
      _db.execute('delete from chat_people where chat_id in (select value from json_each(?))', [list]);
      _db.execute('delete from chats where id in (select value from json_each(?))', [list]);
      setNote('copy now', 'yes');
    });
    for (final r in _db.select("select print from files where state = 'erasing'")) {
      _finishFile(r['print'] as String);
    }
    for (final d in [..._drafts.values.where((d) => here.contains(d.chat))]) {
      dropDraft(d.id);
    }
    copyIfDue();
  }

  // ---------- files

  /// The message [id] brings a file: remembers which one, and tells the server at once when it is here already (R8) or isn't wanted.
  void _pointer(String id, Map<String, dynamic> d, bool hidden) {
    final print = d['print'], size = d['size'], type = d['type'], rn = (d['rn'] as num?)?.toInt() ?? 0;
    if (print is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(print) || size is! num || type is! String) return;
    _db.execute("insert or ignore into files(print, size, type, state) values(?, ?, ?, 'waiting')", [print, size.toInt(), type]);
    _db.execute('insert into file_links(message_id, print, rn) values(?, ?, ?) on conflict(message_id) do update set rn = excluded.rn', [id, print, rn]);
    if (_removedAfter(print, rn)) return;
    // Shared again after a removal that allowed it, or after it was erased here: it may come once more.
    _db.execute("update files set state = 'waiting' where print = ? and state in ('missing', 'asked', 'removed')", [print]);
    if (hidden || _state(print) == 'here') _db.execute('insert or ignore into file_tell values(?)', [id]);
  }

  bool _removedAfter(String print, int rn) => _db.select('select 1 from removals where print = ? and no > ?', [print, rn]).isNotEmpty;
  String? _state(String print) => _db.select('select state from files where print = ?', [print]).firstOrNull?['state'] as String?;

  Directory get _folder => Directory(_path('files'));

  /// Where a file is, or would be. The ending comes from its type, never from the sender.
  File fileAt(String print, String type) => File('${_folder.path}/$print.${extensionOf(type)}');

  static String printOf(List<int> bytes) => '${sha256.convert(bytes)}';

  /// Puts the bytes into the folder, whole or not at all (P1), and notes that they are here. One copy, however many messages point to it (D4).
  /// The caller has checked that [print] is theirs.
  void keepFile(String print, String type, Uint8List bytes) {
    final to = fileAt(print, type);
    if (!to.existsSync() || to.lengthSync() != bytes.length) {
      _folder.createSync(recursive: true);
      final half = File('${(Directory(_path('tmp'))..createSync()).path}/$print');
      half.writeAsBytesSync(bytes, flush: true);
      _step('file half way');
      half.renameSync(to.path);
      _step('file in the folder');
    }
    _act(() {
      _db.execute(
          "insert into files(print, size, type, state, saved_at) values(?, ?, ?, 'here', ?) on conflict(print) do update set state = 'here', saved_at = excluded.saved_at", [print, bytes.length, type, _ms]);
      _tellAll(print);
    });
  }

  /// A file that is only looked at, like a reported one. The folder is emptied at every start.
  File aside(String type, Uint8List bytes) => File('${(Directory(_path('tmp'))..createSync()).path}/reported.${extensionOf(type)}')..writeAsBytesSync(bytes, flush: true);

  /// P3: for every message on this phone that points to it.
  void _tellAll(String print) => _db.execute(
      "insert or ignore into file_tell select l.message_id from file_links l join messages m on m.id = l.message_id where l.print = ? and m.no is not null and m.state = 'got'", [print]);

  /// Messages whose file is here or not needed, and the server doesn't know it yet.
  List<String> get filesToTell => [for (final r in _db.select('select id from file_tell limit 500')) r['id'] as String];
  void filesTold(List<String> ids) => _act(() {
        for (final id in ids) {
          _db.execute('delete from file_tell where id = ?', [id]);
        }
      });

  /// "This phone has sent this photo before": from the original to the version that was made of it.
  String? sentAs(String source) => _db.select("select s.print from source_prints s join files f on f.print = s.print where s.source = ? and f.state = 'here'", [source]).firstOrNull?['print'] as String?;
  void noteSource(String source, String print) => _db.execute('insert into source_prints values(?, ?) on conflict(source) do update set print = excluded.print', [source, print]);

  /// The file of a message, as it stands on this phone. Null for a message without one.
  ChatFile? file(String message) {
    final r = _db.select('select f.*, l.rn, m.data, m.kind, (select 1 from removals x where x.print = f.print and x.no > ifnull(l.rn, x.no) limit 1) as gone '
        'from file_links l join files f on f.print = l.print join messages m on m.id = l.message_id where l.message_id = ?', [message]).firstOrNull;
    return r == null ? null : ChatFile._(r, fileAt(r['print'] as String, r['type'] as String));
  }

  /// Every file this phone has, the newest first, with the messages that point to it.
  List<({String print, String type, int size, String? name, int savedAt, File file, List<ChatMessage> uses})> get myFiles => [
        for (final f in _db.select("select * from files where state = 'here' order by saved_at desc"))
          () {
            final uses = [
              for (final r in _db.select('select m.* from file_links l join messages m on m.id = l.message_id where l.print = ? and m.hidden_at is null and m.gone_at is null order by m.at desc', [f['print']]))
                ChatMessage._(r, _ms)
            ];
            return (
              print: f['print'] as String, type: f['type'] as String, size: f['size'] as int, name: uses.map((m) => m.fileName).nonNulls.firstOrNull, //
              savedAt: (f['saved_at'] as int?) ?? 0, file: fileAt(f['print'] as String, f['type'] as String), uses: uses,
            );
          }()
      ];

  /// The server has these messages' files, and no others: one that still "waits" here was dropped (14 days), so it can only be asked for.
  void onlyWaiting(Iterable<String> messages) => _db.execute(
      "update files set state = 'missing' where state = 'waiting' and print not in (select l.print from file_links l where l.message_id in (select value from json_each(?)))", [jsonEncode([...messages])]);

  void fileState(String print, String state) => _db.execute('update files set state = ? where print = ?', [state, print]);

  /// "Erase from this phone", the person's own choice (P5). False while a message with it still waits to go out (P4).
  bool eraseFile(String print) {
    if (_db.select('select 1 from outbox o join file_links l on l.message_id = o.id where l.print = ?', [print]).isNotEmpty) return false;
    _act(() => _db.execute("update files set state = 'erasing' where print = ? and state = 'here'", [print]));
    _finishFile(print);
    return true;
  }

  void _finishFile(String print) {
    final r = _db.select('select type, state from files where print = ?', [print]).firstOrNull;
    final to = switch (r?['state']) { 'erasing' => 'missing', 'removing' => 'removed', _ => null };
    if (to == null) return;
    final f = fileAt(print, r!['type'] as String);
    if (f.existsSync()) f.deleteSync();
    _step('file deleted');
    _db.execute('update files set state = ? where print = ?', [to, print]);
  }

  /// The number of the last removal this phone has done.
  int get removedUpTo => int.parse(_meta('removed') ?? '0');

  /// What the club removed (D6): the file goes, for every message that was sent before the removal. One that was shared again after it stays.
  void applyRemovals(List<Map<String, dynamic>> list) {
    if (list.isEmpty) return;
    _removals(list, _write('removals', {'list': list}));
  }

  void _removals(List<Map<String, dynamic>> list, int line) {
    _act(() {
      for (final x in list) {
        final no = x['no'] as int, print = x['print'] as String;
        _db.execute('insert or ignore into removals values(?, ?)', [no, print]);
        // P4: my own that hasn't gone yet is refused, with the reason.
        for (final r in _db.select('select o.id from outbox o join file_links l on l.message_id = o.id where l.print = ?', [print])) {
          _db.execute("update messages set state = 'refused', why = 'Removed by the club.' where id = ?", [r['id']]);
          _db.execute('delete from outbox where id = ?', [r['id']]);
        }
        _db.execute("update messages set data = json_remove(data, '\$.preview') where data is not null and id in (select message_id from file_links where print = ? and ifnull(rn, 0) < ?)", [print, no]);
        if (_db.select('select 1 from file_links where print = ? and rn >= ?', [print, no]).isEmpty) {
          _db.execute("update files set state = case when state in ('here', 'erasing', 'removing') then 'removing' else 'removed' end where print = ?", [print]);
        }
        _db.execute("insert into meta values('removed', ?) on conflict(k) do update set v = max(cast(v as integer), excluded.v)", [no]);
      }
    }, line);
    for (final x in list) {
      _finishFile(x['print'] as String);
    }
  }

  /// At start: finishes what was half done, and makes the notes and the folder say the same.
  void _checkFiles() {
    final tmp = Directory(_path('tmp'));
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    for (final r in _db.select("select print from files where state in ('erasing', 'removing')")) {
      _finishFile(r['print'] as String);
    }
    final there = <String, File>{};
    if (_folder.existsSync()) {
      for (final f in _folder.listSync().whereType<File>()) {
        there[f.uri.pathSegments.last.split('.').first] = f;
      }
    }
    for (final r in _db.select('select print, size, state from files')) {
      final f = there.remove(r['print']), state = r['state'];
      if (state == 'removed') {
        f?.deleteSync();
      } else if (f == null) {
        if (state == 'here') _db.execute("update files set state = 'missing' where print = ?", [r['print']]);
      } else if (f.lengthSync() != r['size']) {
        f.renameSync('${f.path}.damaged'); // set aside, not deleted
        _db.execute("update files set state = 'missing' where print = ?", [r['print']]);
      } else if (state != 'here') {
        _db.execute("update files set state = 'here', saved_at = ? where print = ?", [_ms, r['print']]);
        _tellAll(r['print'] as String);
      }
    }
    // Whole, and not in the notes: after the database was put back from its copy. It shows in My files.
    for (final f in there.entries) {
      final type = typeOfExtension(f.value.path.split('.').last);
      if (type == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(f.key) || printOf(f.value.readAsBytesSync()) != f.key) continue;
      // Removed by the club, and no message brought it again.
      if (_removedAfter(f.key, 0)) {
        f.value.deleteSync();
        continue;
      }
      _db.execute("insert into files(print, size, type, state, saved_at) values(?, ?, ?, 'here', ?)", [f.key, f.value.lengthSync(), type, _ms]);
    }
  }

  // ---------- recordings that aren't sent yet

  // The folder itself is the list: "chat_id.aac". The id is the message's from its first second, so "sent already" means that a message
  // with this id exists, and nothing else. A crash can lose neither the list nor the sound.
  Directory get _speech => Directory(_path('drafts'));
  final _drafts = <String, VoiceDraft>{};

  /// What was recorded and not sent in this chat, or null. One at a time.
  VoiceDraft? draft(String chat) => _drafts.values.where((d) => d.chat == chat && d.length > Duration.zero).firstOrNull;

  VoiceDraft startDraft(String chat) {
    final id = newId();
    _speech.createSync(recursive: true);
    return _drafts[id] = VoiceDraft._(id, chat, File('${_speech.path}/${chat}_$id.aac'), Duration.zero);
  }

  /// Cuts it to its last whole frame. Null, and gone, when it is shorter than [shortest].
  VoiceDraft? endDraft(String id, {Duration shortest = const Duration(seconds: 1)}) {
    final d = _drafts[id];
    if (d == null) return null;
    if (d.file.existsSync()) {
      final b = d.file.readAsBytesSync(), s = soundOf(b);
      if (s.length >= shortest) {
        if (s.bytes < b.length) {
          final f = d.file.openSync(mode: FileMode.append);
          try {
            f.truncateSync(s.bytes);
          } finally {
            f.closeSync();
          }
        }
        return _drafts[id] = VoiceDraft._(id, d.chat, d.file, s.length);
      }
    }
    dropDraft(id);
    return null;
  }

  void dropDraft(String id) {
    final d = _drafts.remove(id);
    if (d != null && d.file.existsSync()) d.file.deleteSync();
  }

  /// Send was pressed. The recording is copied, not moved: it goes only after the message is saved (P1, P2).
  String? sendDraft(String id, {String? replyTo}) {
    final d = _drafts[id];
    if (d == null || !d.file.existsSync()) return null;
    final b = d.file.readAsBytesSync(), print = printOf(b);
    keepFile(print, 'audio/aac', b);
    sendFile(d.chat, {'print': print, 'type': 'audio/aac', 'size': b.length, 'seconds': max(1, (d.length.inMilliseconds / 1000).round())}, kind: 'voice', id: id, replyTo: replyTo);
    dropDraft(id);
    return id;
  }

  /// At start, after the database is whole: what was sent goes, what was cut off by a crash is offered in its chat.
  void _checkDrafts() {
    if (!_speech.existsSync()) return;
    for (final f in _speech.listSync().whereType<File>()) {
      final name = RegExp(r'^(.+)_([0-9a-f-]{36})\.aac$').firstMatch(f.uri.pathSegments.last);
      if (name == null) continue;
      final id = name[2]!;
      _drafts[id] = VoiceDraft._(id, name[1]!, f, Duration.zero);
      _db.select('select 1 from messages where id = ?', [id]).isNotEmpty ? dropDraft(id) : endDraft(id);
    }
  }

  void played(String id) => _db.execute('update messages set played_at = ? where id = ? and played_at is null', [_ms, id]);

  // ---------- files on their way out

  /// My messages whose file still has to go up, with the key it is locked with. The key stays the same for all tries, so that a file that is
  /// up already, while the answer was lost, still opens.
  List<({ChatMessage message, String key})> get uploads => [
        for (final r in _db.select('select m.*, u.key as lock from uploads u join outbox o on o.id = u.id join messages m on m.id = u.id where u.up = 0 and o.created_at >= ? order by m.pos', [_ms - askAfter.inMilliseconds]))
          (message: ChatMessage._(r, _ms), key: r['lock'] as String)
      ];
  String? uploadKey(String id) => _db.select('select key from uploads where id = ? and up = 1', [id]).firstOrNull?['key'] as String?;
  void uploaded(String id) => _db.execute('update uploads set up = 1 where id = ?', [id]);

  /// The server hasn't got it after all: it goes up once more, with a new key.
  void uploadAgain(String id) => _db.execute('update uploads set up = 0, key = ? where id = ?', [newKey(), id]);

  static const _knownKeys = {'chat', 'no', 'id', 'by', 'kind', 'body', 'salt', 're', 'at', 'gone', 'data'};

  /// What the message brings besides its words. Unknown parts are kept for a newer version of the app.
  static String? _data(Map<String, dynamic> e) {
    final more = {for (final x in e.entries) if (!_knownKeys.contains(x.key)) x.key: x.value};
    if (e['data'] == null && more.isEmpty) return null;
    return jsonEncode(more.isEmpty ? e['data'] : {'data': e['data'], ...more});
  }

  /// The phone's own numbers for chat_pull and chat_ack.
  List<Map<String, dynamic>> get numbers => [
        for (final r in _db.select("select id, stay, after_no, gone_after, rev from chats where state <> 'over'"))
          {'chat': r['id'], 'stay': r['stay'], 'no': r['after_no'], 'gone': r['gone_after'], 'rev': r['rev']}
      ];

  /// The id of this app on this phone, made here at random.
  String get phoneId => _meta('phone')!;

  String? _meta(String k) => _db.select('select v from meta where k = ?', [k]).firstOrNull?['v'] as String?;

  /// For the test of a full phone: the largest number of pages the database may have.
  @visibleForTesting
  void testLimit(int pages) => _db.execute('pragma max_page_count = $pages');

  /// Small notes, like "has read the first notice".
  String? note(String k) => _meta('note.$k');
  void setNote(String k, String v) => _db.execute('insert into meta values(?, ?) on conflict(k) do update set v = excluded.v', ['note.$k', v]);

  /// What the club set for this member (step 024), as it came with the last pull. Whose messages they don't want to see counts in [groups].
  void setCare(Map<String, dynamic> care) {
    final text = jsonEncode(care);
    if (note('care') == text) return;
    _act(() {
      setNote('care', text);
      _db.execute('delete from blocked');
      for (final b in ((care['blocked'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
        _db.execute('insert or ignore into blocked values(?)', [b['id']]);
      }
    });
  }

  /// For a report: this message and up to 5 before and after it, with their words and the part that proves them. Null when the words are gone.
  List<Map<String, dynamic>>? evidence(String id) {
    final m = message(id);
    if (m == null || m.no == null || m.words == null) return null;
    List<Row> side(String sign, String order) => _db.select(
        "select * from messages where chat_id = ? and no $sign ? and kind in ('text', 'file', 'voice') and body is not null order by no $order limit 5", [m.chat, m.no]);
    Map<String, dynamic> about(Row r) {
      final d = r['data'] == null ? null : jsonDecode(r['data'] as String);
      return d is Map ? {'type': ?d['type'], 'name': ?d['name']} : const {};
    }

    return [
      for (final r in [...side('<', 'desc').reversed, ..._db.select('select * from messages where id = ?', [id]), ...side('>', 'asc')])
        {'id': r['id'], 'body': r['body'], 'salt': r['salt'], ...about(r), if (r['first_body'] != null) 'first': {'body': r['first_body'], 'salt': r['first_salt']}}
    ];
  }

  bool isBlocked(String? person) => person != null && _db.select('select 1 from blocked where id = ?', [person]).isNotEmpty;

  // ---------- my own acts

  /// Keeps a message and puts it in line to be sent. Returns its id, which it has for life.
  /// [mentions]: people whose name stands in the words after an @.
  String send(String chat, String body, {String? replyTo, List<ChatPerson> mentions = const []}) {
    final m = {
      'id': newId(), 'chat': chat, 'by': me, 'body': body, 're': replyTo, 'salt': _hex(16), 'at': _ms, //
      if (mentions.isNotEmpty) 'mentions': [for (final p in mentions) {'id': p.id, 'name': p.name}],
    };
    _send(m, _write('send', m));
    return m['id'] as String;
  }

  /// The same for a file that is in the folder already ([keepFile]). [file]: print, type, size, and what the others see before they have it.
  String sendFile(String chat, Map<String, dynamic> file, {String body = '', String? replyTo, String kind = 'file', String? id}) {
    final m = {'id': id ?? newId(), 'chat': chat, 'by': me, 'kind': kind, 'body': body, 're': replyTo, 'salt': _hex(16), 'at': _ms, 'file': file, 'key': newKey()};
    _send(m, _write('send', m));
    return m['id'] as String;
  }

  void _send(Map<String, dynamic> m, int line) {
    _act(() {
      if (_db.select('select 1 from messages where id = ?', [m['id']]).isNotEmpty) return;
      final last = (_db.select('select max(pos) as p from messages where pos >= ?', [_lastPlace]).first['p'] as num?)?.toDouble() ?? 0;
      _db.execute(
          "insert into messages(id, chat_id, pos, sender, kind, body, data, salt, reply_to, at, state) values(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'waiting')",
          [m['id'], m['chat'], max(last + 1, _lastPlace + (m['at'] as int)), m['by'], m['kind'] ?? 'text', m['body'], m['file'] != null ? jsonEncode(m['file']) : m['mentions'] != null ? jsonEncode({'mentions': m['mentions']}) : null, m['salt'], m['re'], m['at']]);
      _step('message without its place in the line');
      if (m['file'] case final Map<String, dynamic> f?) {
        _db.execute("insert or ignore into files(print, size, type, state) values(?, ?, ?, 'missing')", [f['print'], f['size'], f['type']]);
        _db.execute('insert into file_links(message_id, print) values(?, ?)', [m['id'], f['print']]);
        _db.execute('insert into uploads(id, key) values(?, ?)', [m['id'], m['key']]);
      }
      _db.execute('insert into outbox values(?, ?)', [m['id'], m['at']]);
    }, line);
  }

  /// My own messages without a number yet stand after all others, in the order they were written.
  static const _lastPlace = 1e14;

  /// Tries a message once more that was refused, or that waited so long that the app asks first.
  void again(String id) {
    final line = _write('again', {'id': id});
    _again(id, _ms, line);
  }

  void _again(String id, int at, int line) => _act(() {
        final m = _db.select("select id from messages where id = ? and no is null and state in ('waiting', 'refused') and hidden_at is null", [id]);
        if (m.isEmpty) return;
        _db.execute("update messages set state = 'waiting', why = null, at = ? where id = ?", [at, id]);
        _db.execute('insert into outbox values(?, ?) on conflict(id) do update set created_at = excluded.created_at', [id, at]);
      }, line);

  /// "Delete for me", and "Do not send" for one that hasn't gone.
  void hide(String id) {
    final line = _write('hide', {'id': id});
    _hide(id, _ms, line);
  }

  void _hide(String id, int at, int line) => _act(() {
        _db.execute('delete from outbox where id = ?', [id]);
        _db.execute('update messages set hidden_at = ? where id = ? and hidden_at is null', [at, id]);
        // Its file hasn't come yet: this phone doesn't need it any more, unless another message brings it too.
        _db.execute("insert or ignore into file_tell select l.message_id from file_links l join files f on f.print = l.print join messages m on m.id = l.message_id where l.message_id = ? and f.state <> 'here' and m.state = 'got'", [id]);
      }, line);

  /// The server took it.
  void sent(String id, int no, int at, {int? rn}) => _act(() {
        _db.execute('update file_links set rn = ? where message_id = ?', [rn ?? 0, id]);
        _db.execute('delete from uploads where id = ?', [id]);
        _db.execute("update messages set no = ?, pos = ?, at = ?, state = 'sent', why = null where id = ? and no is null", [no, no, at, id]);
        _step('marking sent');
        _db.execute('delete from outbox where id = ?', [id]);
        // Pressed "Do not send" while it was on its way.
        _db.execute('insert or ignore into to_delete select id from messages where id = ? and hidden_at is not null', [id]);
      });

  /// The server said no. The words stay, with the reason; it isn't tried again by itself.
  void refused(String id, String why) => _refused(id, why, _write('refused', {'id': id, 'why': why}));

  void _refused(String id, String why, int line) => _act(() {
        _db.execute("update messages set state = 'refused', why = ? where id = ? and no is null", [why, id]);
        _db.execute('delete from outbox where id = ?', [id]);
      }, line);

  /// Deleted for everyone by me: the server has the mark already.
  void goneForAll(String id) => _act(() {
        _db.execute("update messages set gone_at = ?, gone_by = 'sender' where id = ? and gone_at is null", [_ms, id]);
        _db.execute('delete from to_delete where id = ?', [id]);
      });

  static const askAfter = Duration(hours: 24);

  /// What waits to go out, oldest first. One that waited for more than 24 hours asks first (R12), and what comes after it
  /// in the same chat doesn't wait for the answer.
  List<ChatMessage> get outbox => [
        for (final r in _db.select('select m.* from outbox o join messages m on m.id = o.id where o.created_at >= ? order by m.pos', [_ms - askAfter.inMilliseconds])) ChatMessage._(r, _ms)
      ];

  bool waits(String id) => _db.select('select 1 from outbox where id = ?', [id]).isNotEmpty;

  List<String> get toDelete => [for (final r in _db.select('select id from to_delete')) r['id'] as String];

  void read(String chat) => _db.execute('update chats set read_no = max(read_no, last_no) where id = ?', [chat]);

  /// Groups where I have read more than the server knows: id and number.
  Map<String, int> get readToTell => {for (final r in _db.select("select id, read_no from chats where read_no > read_told and state in ('open', 'closed')")) r['id'] as String: r['read_no'] as int};
  void readTold(String chat, int no) => _db.execute('update chats set read_told = max(read_told, ?) where id = ?', [no, chat]);

  /// Deleted words stay for 7 days, unseen, so that a message can still be reported. Then they go.
  void _tidy() {
    final before = _ms - wipeAfter.inMilliseconds;
    _db.execute('update messages set body = null, salt = null, data = null where (gone_at < ? or hidden_at < ?) and (body is not null or data is not null)', [before, before]);
    if (steps.length >= 5) {
      _db.execute('update messages set first_body = null, first_salt = null where first_body is not null and (body is null or at < ?)', [_ms - firstWordsStay.inMilliseconds]);
    }
  }

  // ---------- what the screens show

  List<ChatGroup> get groups {
    final rows = _db.select('''
select c.*, (select count(*) from chat_people p where p.chat_id = c.id) as size,
  (select count(*) from messages m where m.chat_id = c.id and m.no > c.read_no and m.state = 'got' and m.kind <> 'system' and m.gone_at is null and m.hidden_at is null and m.sender is not ? and m.sender not in (select id from blocked)) as unread,
  exists(select 1 from messages m, json_each(m.data, '\$.mentions') x where m.chat_id = c.id and m.no > c.read_no and m.state = 'got' and m.kind = 'text' and m.gone_at is null and m.hidden_at is null
    and m.sender not in (select id from blocked) and x.type = 'object' and x.value ->> 'id' = ?) as named,
  (select m.id from messages m where m.chat_id = c.id and m.hidden_at is null and m.kind <> 'gap' order by m.pos desc limit 1) as newest
from chats c''', [me, me]);
    final list = [
      for (final r in rows) ChatGroup._(r, r['newest'] == null ? null : message(r['newest'] as String), _ms),
    ];
    list.sort((a, b) => (b.newest?.at ?? 0).compareTo(a.newest?.at ?? 0));
    return list;
  }

  ChatGroup? group(String id) => groups.where((g) => g.id == id).firstOrNull;

  /// Up to [limit] messages, oldest first: the newest, or those before the place [before].
  List<ChatMessage> messages(String chat, {double? before, int limit = 50}) => _db
      .select('select * from messages where chat_id = ? and hidden_at is null and pos < ? order by pos desc limit ?', [chat, before ?? double.maxFinite, limit])
      .map((r) => ChatMessage._(r, _ms))
      .toList()
      .reversed
      .toList();

  ChatMessage? message(String id) {
    final r = _db.select('select * from messages where id = ?', [id]).firstOrNull;
    return r == null ? null : ChatMessage._(r, _ms);
  }

  ChatPerson? person(String id) {
    final r = _db.select('select * from people where id = ?', [id]).firstOrNull;
    return r == null ? null : ChatPerson._(r);
  }

  List<ChatPerson> people(String chat) =>
      [for (final r in _db.select('select p.* from chat_people c join people p on p.id = c.person_id where c.chat_id = ? order by c.place', [chat])) ChatPerson._(r)];

  // ---------- random

  static final _random = Random.secure();
  static String _hex(int bytes) => [for (var i = 0; i < bytes; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();

  static String newKey() => _hex(32);
  static String newSalt() => _hex(16);

  /// A random UUID.
  static String newId() {
    final h = _hex(16);
    final v = (int.parse(h[16], radix: 16) & 3 | 8).toRadixString(16);
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-4${h.substring(13, 16)}-$v${h.substring(17, 20)}-${h.substring(20)}';
  }
}

class _Damaged implements Exception {
  const _Damaged();
}

/// Written by a newer version of the app. Nothing is changed.
class ChatStoreTooNew implements Exception {
  const ChatStoreTooNew();
}

/// The files are there, and the key that opens them isn't.
class ChatStoreLocked implements Exception {
  const ChatStoreLocked();
}

class ChatPerson {
  ChatPerson({required this.id, required this.name, this.registered, this.card, this.element, this.staff = false, this.former = false, this.onChat = true});
  ChatPerson._(Row r) : this(id: r['id'], name: r['name'], registered: r['registered'], card: r['card'], element: r['element'], staff: r['staff'] == 1, former: r['former'] == 1);

  /// From chat_people_find.
  ChatPerson.fromJson(Map<String, dynamic> j)
      : this(id: j['id'], name: j['name'], registered: j['registered'], card: (j['card'] as num?)?.toInt(), element: j['element'], staff: j['staff'] == true, onChat: j['chat'] != false);

  /// [name] is the one they chose to show. [registered] is the one the club knows (D15).
  final String id, name;
  final String? registered;
  final int? card;
  final String? element;
  final bool staff, former;

  /// Has a phone with chat, so that a message can reach them. Only the server knows it; one from before step 033 doesn't say.
  final bool onChat;
}

class ChatGroup {
  ChatGroup._(Row r, this.newest, int now)
      : id = r['id'],
        name = r['name'],
        colour = r['colour'],
        who = r['who'],
        owner = r['owner'],
        state = r['state'],
        size = r['size'],
        unread = r['unread'],
        named = r['named'] == 1,
        readNo = r['read_no'],
        lastNo = r['last_no'],
        picture = r['picture'],
        sort = r['sort'],
        withId = r['with_id'],
        canUndo = r['undo_until'] != null && (r['undo_until'] as int) > now;

  final String id, name, who, state;
  final String? owner;

  /// 'open', 'closed', 'left', 'removed', or 'over': the server has forgotten it.
  final int colour, size, unread, readNo, lastNo;
  final ChatMessage? newest;
  final bool canUndo;

  /// Somebody wrote my name after an @, in a message I haven't read.
  final bool named;

  /// A small JPEG, or null: then its first letter on its colour.
  final Uint8List? picture;

  bool get isIn => state == 'open' || state == 'closed';

  /// 'group', 'club': one member and the club's staff, or 'direct': two people. [withId]: the member, or who was written to.
  final String sort;
  final String? withId;
  bool get isGroup => sort == 'group';
}

/// Kinds of messages that bring a file.
const fileKinds = {'file', 'voice'};

class ChatMessage {
  ChatMessage._(Row r, int now)
      : id = r['id'],
        chat = r['chat_id'],
        no = r['no'],
        pos = (r['pos'] as num).toDouble(),
        sender = r['sender'],
        kind = r['kind'],
        body = r['gone_at'] == null ? r['body'] : null,
        data = r['data'] == null || r['gone_at'] != null ? null : jsonDecode(r['data'] as String),
        salt = r['salt'],
        words = r['body'],
        replyTo = r['reply_to'],
        at = r['at'],
        why = r['why'],
        hidden = r['hidden_at'] != null,
        played = r['played_at'] != null,
        edited = r['edited_no'] != null,
        goneBy = r['gone_at'] == null ? null : (r['gone_by'] ?? 'sender'),
        state = r['state'] == 'waiting' && now - (r['at'] as int) > ChatStore.askAfter.inMilliseconds ? 'old' : r['state'];

  final String id, chat, kind;
  final int? no;
  final double pos;

  /// Deleted on this phone only.
  final bool hidden;

  /// The writer changed the words after it was sent.
  final bool edited;

  /// A voice message I have listened to. Only this phone knows.
  final bool played;
  final String? sender, body, replyTo, why;
  final Object? data;

  /// Only for sending and for a report. [words] is there for 7 days after a delete, and is never shown then.
  final String? salt, words;
  final int at;

  /// 'waiting', 'old' (waited too long: ask first), 'sent', 'got' or 'refused'.
  final String state;

  /// 'sender' or 'staff' when it was deleted for everyone.
  final String? goneBy;

  /// Made by a newer version of the app.
  bool get isUnknown => !const {'text', 'system', 'gap', ...fileKinds}.contains(kind);

  /// It brings a file: a photo, a document or a voice message.
  bool get isFile => fileKinds.contains(kind);
  bool get isVoice => kind == 'voice';
  Map<String, dynamic> get _file => isFile && data is Map ? (data! as Map).cast<String, dynamic>() : const {};

  /// Who is mentioned with an @, with the name that stands in the words.
  List<({String id, String name})> get mentions => [
        if (kind == 'text' && data is Map && (data! as Map)['mentions'] is List)
          for (final x in (data! as Map)['mentions'] as List)
            if (x is Map && x['id'] is String && x['name'] is String) (id: x['id'] as String, name: x['name'] as String)
      ];

  /// The name the sender's phone gave with a document. Only for reading: the app never uses it for a place on the phone.
  String? get fileName => _file['name'] as String?;
  String? get fileType => _file['type'] as String?;
  bool get isPhoto => (fileType ?? '').startsWith('image/');
}

/// A file as it stands on this phone, seen from one message.
class ChatFile {
  ChatFile._(Row r, this.file)
      : print = r['print'],
        type = r['type'],
        size = r['size'],
        state = r['gone'] != null ? 'removed' : r['state'],
        _data = r['data'] == null ? const {} : (jsonDecode(r['data'] as String) as Map).cast<String, dynamic>();

  final String print, type;
  final int size;
  final File file;

  /// 'here'; 'waiting': it comes by itself or after a tap; 'asked': the sender's phone was asked; 'missing'; 'removed' by the club.
  final String state;
  final Map<String, dynamic> _data;

  bool get isPhoto => type.startsWith('image/');
  bool get here => state == 'here';
  bool get isVoice => type.startsWith('audio/');

  /// As the sender's phone says. When the file is here it is counted instead.
  Duration get said => Duration(seconds: ((_data['seconds'] as num?) ?? 0).clamp(0, 3600).toInt());
  String? get name => _data['name'] as String?;

  /// Width by height, for the space it takes before it is here.
  double get shape {
    final w = _data['w'], h = _data['h'];
    return w is num && h is num && w > 0 && h > 0 ? (w / h).clamp(.4, 2.5).toDouble() : 1;
  }

  Uint8List? get preview {
    final p = _data['preview'];
    if (p is! String) return null;
    try {
      return base64.decode(p);
    } on FormatException {
      return null;
    }
  }

  /// What another message needs to bring the same file, for "Send on".
  Map<String, dynamic> get details => {'print': print, 'type': type, 'size': size, for (final k in const ['name', 'w', 'h', 'preview', 'seconds']) k: ?_data[k]};
}

/// A recording that isn't sent yet. [length] is zero while it is being made.
class VoiceDraft {
  const VoiceDraft._(this.id, this.chat, this.file, this.length);

  final String id, chat;
  final File file;
  final Duration length;
}

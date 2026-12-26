import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqlite3/sqlite3.dart';

/// The home of the chats on this phone: an encrypted SQLite file (docs/chat.md section 5, docs/chat-phone.md).
///
/// The server drops a message once this phone says that it has it, so nothing here may be lost or doubled:
/// * P1 A page that came in, and my own Send and Delete, go into the journal first, then into the database.
/// * P2 One act is one transaction.
/// * P3 The server is told only after that.
/// * P8 A deleted message keeps its row, so an event that comes twice can't bring it back.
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
  ];

  static const wipeAfter = Duration(days: 7);

  /// Opens the store in [dir], or makes it. [key]: 64 hex digits from the phone's key store.
  /// Throws [ChatStoreTooNew] when a newer app wrote it, and [ChatStoreLocked] when the key is not the right one.
  static ChatStore open(Directory dir, String key, String me,
      {List<String> steps = versions, DateTime Function() now = DateTime.now, void Function(String step)? onStep}) {
    dir.createSync(recursive: true);
    final s = ChatStore._(dir, key, me, steps, now, onStep);
    s._openJournal();
    try {
      s._db = s._connect('chat.db');
      if (File(s._path('open')).existsSync() && s._db.select('pragma quick_check').first.values.first != 'ok') throw const _Damaged();
      s._upgrade();
      s._replay();
    } on Object catch (e) {
      if (!_damage(e)) rethrow;
      s._rebuild();
    }
    File(s._path('open')).writeAsStringSync('');
    s._db.execute('insert or ignore into meta values(?, ?)', ['phone', newId()]);
    s._tidy();
    return s;
  }

  void close() {
    _db.close();
    _journal.close();
    final mark = File(_path('open'));
    if (mark.existsSync()) mark.deleteSync();
  }

  String _path(String name) => '${dir.path}/$name';
  void _step(String name) => _onStep?.call(name);
  int get _ms => _now().millisecondsSinceEpoch;

  Database _connect(String name) {
    final db = sqlite3.open(_path(name));
    try {
      db.execute("pragma key = 'raw:$_key'");
      // Full: with less, a message can vanish after a power cut, and the server has dropped it already.
      db.execute('pragma journal_mode = wal; pragma synchronous = full; pragma foreign_keys = on; pragma secure_delete = on');
      db.select('select count(*) from sqlite_schema');
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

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
      _connect(name).close();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _remove(String name) {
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
    if (have > steps.length) {
      _db.close();
      _journal.close();
      throw const ChatStoreTooNew();
    }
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
    if (_ms - last < const Duration(days: 1).inMilliseconds) return;
    try {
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
    // "Do not send" was pressed while it was on its way, and it arrived all the same: take it back from everybody.
    if (known != null && known['hidden_at'] != null && known['state'] == 'waiting') _db.execute('insert or ignore into to_delete values(?)', [id]);
    _db.execute('update chats set after_no = max(after_no, ?), last_no = max(last_no, ?) where id = ?', [no, no, chat]);
    if (e['kind'] == 'system' && e['data'] is Map && (e['data'] as Map)['what'] == 'former') {
      _db.execute("insert into people(id, name, former) values(?, 'Former member', 1) on conflict(id) do update set name = 'Former member', registered = null, card = null, element = null, staff = 0, former = 1",
          [(e['data'] as Map)['who']]);
    }
  }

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
        "select id, body, salt from messages where chat_id = ? and no $sign ? and kind = 'text' and body is not null order by no $order limit 5", [m.chat, m.no]);
    return [
      for (final r in [...side('<', 'desc').reversed, ..._db.select('select id, body, salt from messages where id = ?', [id]), ...side('>', 'asc')])
        {'id': r['id'], 'body': r['body'], 'salt': r['salt']}
    ];
  }

  // ---------- my own acts

  /// Keeps a message and puts it in line to be sent. Returns its id, which it has for life.
  String send(String chat, String body, {String? replyTo}) {
    final m = {'id': newId(), 'chat': chat, 'by': me, 'body': body, 're': replyTo, 'salt': _hex(16), 'at': _ms};
    _send(m, _write('send', m));
    return m['id'] as String;
  }

  void _send(Map<String, dynamic> m, int line) {
    _act(() {
      if (_db.select('select 1 from messages where id = ?', [m['id']]).isNotEmpty) return;
      final last = (_db.select('select max(pos) as p from messages where pos >= ?', [_lastPlace]).first['p'] as num?)?.toDouble() ?? 0;
      _db.execute(
          "insert into messages(id, chat_id, pos, sender, kind, body, salt, reply_to, at, state) values(?, ?, ?, ?, 'text', ?, ?, ?, ?, 'waiting')",
          [m['id'], m['chat'], max(last + 1, _lastPlace + (m['at'] as int)), m['by'], m['body'], m['salt'], m['re'], m['at']]);
      _step('message without its place in the line');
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
      }, line);

  /// The server took it.
  void sent(String id, int no, int at) => _act(() {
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
    _db.execute('update messages set body = null, salt = null, data = null where (gone_at < ? or hidden_at < ?) and body is not null', [before, before]);
  }

  // ---------- what the screens show

  List<ChatGroup> get groups {
    final rows = _db.select('''
select c.*, (select count(*) from chat_people p where p.chat_id = c.id) as size,
  (select count(*) from messages m where m.chat_id = c.id and m.no > c.read_no and m.state = 'got' and m.kind <> 'system' and m.gone_at is null and m.hidden_at is null and m.sender is not ? and m.sender not in (select id from blocked)) as unread,
  (select m.id from messages m where m.chat_id = c.id and m.hidden_at is null and m.kind <> 'gap' order by m.pos desc limit 1) as newest
from chats c''', [me]);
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
  ChatPerson({required this.id, required this.name, this.registered, this.card, this.element, this.staff = false, this.former = false});
  ChatPerson._(Row r) : this(id: r['id'], name: r['name'], registered: r['registered'], card: r['card'], element: r['element'], staff: r['staff'] == 1, former: r['former'] == 1);

  /// From chat_people_find.
  ChatPerson.fromJson(Map<String, dynamic> j)
      : this(id: j['id'], name: j['name'], registered: j['registered'], card: (j['card'] as num?)?.toInt(), element: j['element'], staff: j['staff'] == true);

  /// [name] is the one they chose to show. [registered] is the one the club knows (D15).
  final String id, name;
  final String? registered;
  final int? card;
  final String? element;
  final bool staff, former;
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
        readNo = r['read_no'],
        lastNo = r['last_no'],
        canUndo = r['undo_until'] != null && (r['undo_until'] as int) > now;

  final String id, name, who, state;
  final String? owner;

  /// 'open', 'closed', 'left', 'removed', or 'over': the server has forgotten it.
  final int colour, size, unread, readNo, lastNo;
  final ChatMessage? newest;
  final bool canUndo;

  bool get isIn => state == 'open' || state == 'closed';
}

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
        goneBy = r['gone_at'] == null ? null : (r['gone_by'] ?? 'sender'),
        state = r['state'] == 'waiting' && now - (r['at'] as int) > ChatStore.askAfter.inMilliseconds ? 'old' : r['state'];

  final String id, chat, kind;
  final int? no;
  final double pos;

  /// Deleted on this phone only.
  final bool hidden;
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
  bool get isUnknown => !const {'text', 'system', 'gap'}.contains(kind);
}

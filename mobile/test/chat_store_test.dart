import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:anchorclub_mobile/src/chat/chat_api.dart';
import 'package:anchorclub_mobile/src/chat/chat_box.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';
import 'package:anchorclub_mobile/src/chat/chat_sync.dart';
import 'package:anchorclub_mobile/src/chat/phone_folder.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_chat_api.dart';
import 'login_store_test.dart' show FakeBox;
import 'temp_folder.dart';

/// The phone's store for chat, with a real encrypted SQLite file. "Killed" means: the files as they lie on the disk at that moment
/// are opened again. The rules (P1, R12) are those of docs/chat.md.
void main() {
  late Directory base;
  final key = 'ab' * 32;
  setUp(() => base = Directory.systemTemp.createTempSync('chat'));
  tearDown(() => deleteFolder(base));

  var clock = DateTime(2026, 12, 26, 9);
  setUp(() => clock = DateTime(2026, 12, 26, 9));
  var n = 0;
  Directory dir([String? name]) => Directory('${base.path}/${name ?? 'd${n++}'}');
  ChatStore open(Directory d, {String me = 'amy', List<String>? steps, void Function(String)? onStep, String? k}) =>
      closeLater(ChatStore.open(d, k ?? key, me, steps: steps ?? ChatStore.versions, now: () => clock, onStep: onStep));

  FakeChatServer club() => FakeChatServer()
    ..person('gallen', 'Gallen', staff: true)
    ..person('amy', 'Amy', registered: 'Amy Tan')
    ..person('bob', 'Bob')
    ..group('g', 'Tea circle', ['gallen', 'amy', 'bob']);
  int say(FakeChatServer s, String by, String words, {String g = 'g', String? id}) => s.put(s.chats[g]!, id ?? ChatStore.newId(), by, 'text', words, salt: '00');
  Map<String, dynamic> page(FakeChatServer s, ChatStore st) {
    s.answer(st.me, 'chat_phone_add', {'phone': st.phoneId, 'phone_name': 'P'});
    return jsonDecode(jsonEncode(s.answer(st.me, 'chat_pull', {'phone': st.phoneId, 'have': st.numbers}))) as Map<String, dynamic>;
  }

  List<String?> words(ChatStore s, [String g = 'g']) => [for (final m in s.messages(g, limit: 1000)) if (m.kind == 'text') m.goneBy != null ? '(deleted)' : m.body];
  String all(Directory d) => d.listSync().whereType<File>().map((f) => latin1.decode(f.readAsBytesSync())).join();

  group('the files', () {
    test('are encrypted: no word, name or key stands in any of them, and they open only with the key', () {
      final d = dir(), srv = club(), s = open(d);
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Meet me at the greenhouse');
      s.savePage(page(srv, s));
      s.send('g', 'My secret answer');
      s.copyIfDue();
      s.send('g', 'After the copy');
      // Not a short word: three letters come up by chance in that many random ones.
      for (final secret in ['greenhouse', 'My secret', 'After the', 'Tea circle', key]) {
        expect(all(d).contains(secret), isFalse, reason: secret);
      }
      s.close();
      expect(() => open(d, k: 'cd' * 32), throwsA(isA<ChatStoreLocked>()));
      expect(words(open(d)), ['Meet me at the greenhouse', 'My secret answer', 'After the copy']);
    });

    test('it is the encrypted build of SQLite, saving each act for good', () {
      expect(closeDbLater(sqlite3.openInMemory()).select('select sqlite3mc_version() as v').first['v'], contains('Multiple Ciphers'));
      final d = dir();
      open(d).close();
      final db = closeDbLater(sqlite3.open('${d.path}/chat.db'))..execute("pragma key = 'raw:$key'");
      expect(db.select('pragma journal_mode').first.values.first, 'wal');
    });

    test('a newer database is refused and not touched', () {
      final d = dir();
      open(d, steps: [...ChatStore.versions, 'create table later(x)']).close();
      final before = File('${d.path}/chat.db').lengthSync();
      expect(() => open(d), throwsA(isA<ChatStoreTooNew>()));
      expect(File('${d.path}/chat.db').lengthSync(), before);
    });
  });

  group('receiving', () {
    test('a page brings groups, people and words, in order', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      say(srv, 'gallen', 'One');
      say(srv, 'bob', 'Two');
      s.savePage(page(srv, s));
      expect(words(s), ['One', 'Two']);
      final g = s.groups.single;
      expect([g.name, g.size, g.unread, g.newest!.body, g.state], ['Tea circle', 3, 2, 'Two', 'open']);
      expect([s.person('amy')!.registered, s.person('gallen')!.staff], ['Amy Tan', true]);
      s.read('g');
      expect([s.groups.single.unread, s.readToTell], [0, {'g': 2}]);
    });

    test('R1: the same page twice changes nothing', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Once');
      final p = page(srv, s);
      s.savePage(p);
      s.savePage(p);
      expect(words(s), ['Once']);
    });

    test('P8: deleted for me stays away when the same event comes again, deleted for everyone too', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Hide me', id: 'x1');
      say(srv, 'bob', 'Delete me', id: 'x2');
      final p = page(srv, s);
      s.savePage(p);
      s.hide('x1');
      srv.delete(srv.chats['g']!, 'x2', 'sender');
      s.savePage(page(srv, s));
      expect(words(s), ['(deleted)']);
      s.savePage(p);
      expect(words(s), ['(deleted)']);
    });

    test('deleted words go for good after 7 days, and can be reported until then', () {
      final d = dir(), srv = club();
      var s = open(d);
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Rude words', id: 'x');
      s.savePage(page(srv, s));
      s.hide('x');
      expect(s.message('x')!.words, 'Rude words');
      s.close();
      clock = clock.add(const Duration(days: 8));
      s = open(d);
      expect([s.message('x')!.words, s.message('x')!.salt], [null, null]);
    });

    test('R6: missing words are shown once, where they would have been', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Before');
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Lost');
      say(srv, 'bob', 'After');
      srv.drop(srv.chats['g']!, 2);
      final p = page(srv, s);
      s.savePage(p);
      s.savePage(p);
      s.savePage(page(srv, s));
      expect([for (final m in s.messages('g')) m.kind == 'gap' ? 'gap' : m.body], ['Before', 'gap', 'After']);
    });

    test('joining again starts a new stay: older messages are kept, numbers go on from now', () {
      final srv = club(), s = open(dir()), g = srv.chats['g']!;
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Old');
      s.savePage(page(srv, s));
      srv.leave(g, 'amy', 'removed');
      say(srv, 'bob', 'Not for Amy');
      s.savePage(page(srv, s));
      expect(s.groups.single.state, 'removed');
      srv.join(g, 'amy');
      say(srv, 'bob', 'Welcome');
      s.savePage(page(srv, s));
      expect(words(s), ['Old', 'Welcome']);
      expect([for (final m in s.messages('g')) m.kind].contains('gap'), isFalse);
    });

    test('item 37: a kind this version doesn\'t know is kept whole, for a newer one', () {
      final d = dir(), srv = club();
      var s = open(d);
      s.savePage(page(srv, s));
      srv.put(srv.chats['g']!, 'p1', 'bob', 'photo', null, more: {'print': 'abc', 'size': 1234});
      s.savePage(page(srv, s));
      expect(s.message('p1')!.isUnknown, isTrue);
      expect((s.message('p1')!.data! as Map)['print'], 'abc');
      s.close();
      s = open(d, steps: [...ChatStore.versions, "create table odd(print text); insert into odd select data ->> 'print' from messages where kind = 'photo'"]);
      expect(s.message('p1')!.isUnknown, isTrue);
      s.close();
      final db = closeDbLater(sqlite3.open('${d.path}/chat.db'))..execute("pragma key = 'raw:$key'");
      expect(db.select('select print from odd').single['print'], 'abc');
    });

    test('an account that is gone becomes "Former member"', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      srv.put(srv.chats['g']!, 'f', null, 'system', null, data: {'what': 'former', 'who': 'bob'});
      s.savePage(page(srv, s));
      expect([s.person('bob')!.name, s.person('bob')!.registered, s.person('bob')!.former], ['Former member', null, true]);
    });

    test('a group the server has forgotten stays on the phone', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Keep this');
      s.savePage(page(srv, s));
      srv.chats.clear();
      s.savePage(page(srv, s));
      expect([s.groups.single.state, words(s).single, s.numbers], ['over', 'Keep this', isEmpty]);
    });

    test('a server put back from its own backup gives a number twice: both messages are kept', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      say(srv, 'bob', 'First');
      final p = page(srv, s);
      s.savePage(p);
      final twin = jsonDecode(jsonEncode(p)) as Map<String, dynamic>;
      (twin['events'] as List).first
        ..['id'] = 'other'
        ..['body'] = 'Second';
      s.savePage(twin);
      expect(words(s), unorderedEquals(['First', 'Second']));
    });
  });

  group('sending', () {
    test('waits, is sent once, or is refused with the reason and the words', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      final a = s.send('g', 'Hello'), b = s.send('g', 'Too fast');
      expect([for (final m in s.outbox) m.words], ['Hello', 'Too fast']);
      s.sent(a, 1, clock.millisecondsSinceEpoch);
      s.refused(b, 'You were sending too fast.');
      expect([s.message(a)!.state, s.message(b)!.state, s.message(b)!.why, s.message(b)!.body], ['sent', 'refused', 'You were sending too fast.', 'Too fast']);
      expect(s.outbox, isEmpty);
      s.again(b);
      expect([s.message(b)!.state, s.outbox.single.id], ['waiting', b]);
    });

    test('R12: more than 24 hours old: it asks first', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      final a = s.send('g', 'Anyone at the station at 1 pm?');
      clock = clock.add(const Duration(hours: 25));
      expect([s.message(a)!.state, s.outbox], ['old', isEmpty]);
      s.again(a);
      expect([s.message(a)!.state, s.outbox.length], ['waiting', 1]);
      s.hide(a);
      expect([s.outbox, words(s)], [isEmpty, isEmpty]);
    });

    test('"Do not send" while it was on its way: it is taken back from everybody', () {
      final srv = club(), s = open(dir());
      s.savePage(page(srv, s));
      final a = s.send('g', 'Oops'), b = s.send('g', 'Oops too');
      s.hide(a);
      s.hide(b);
      s.sent(a, 1, 0); // the answer came after the tap
      say(srv, 'gallen', 'x');
      final p = page(srv, s);
      (p['events'] as List).add({'chat': 'g', 'no': 2, 'id': b, 'by': 'amy', 'kind': 'text', 'body': 'Oops too', 'salt': '0', 'at': 0});
      s.savePage(p);
      expect(s.toDelete, unorderedEquals([a, b]));
      expect(words(s), ['x']);
    });
  });

  test('a store that can\'t be opened leaves no file open', () {
    final d = dir();
    open(d, steps: [...ChatStore.versions, 'create table more(x)']).close();
    expect(() => open(d), throwsA(isA<ChatStoreTooNew>()));
    expect(() => open(d, k: 'cd' * 32), throwsA(isA<ChatStoreLocked>()));
    expect(() => open(d, steps: [...ChatStore.versions, 'create table more(x)', 'create table odd(x)'], onStep: (s) => throw _Killed(s)), throwsA(isA<_Killed>()));
    expect(openIn(d), isEmpty);
    // Windows says no here when something is still open.
    d.renameSync('${d.path}.moved');
  });

  group('killed at every step', () {
    test('a kill leaves an old -shm behind: it is thrown away, so the copies here go without it', () {
      final srv = club(), d = dir(), s = open(d);
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Only in the -wal so far');
      s.savePage(page(srv, s));
      s.send('g', 'Mine');
      for (final old in [null, <int>[], List.filled(32768, 0), List.filled(32768, 7), [for (var i = 0; i < 65536; i++) i * 31 % 256]]) {
        final k = dir();
        copyAsKilled(d, k);
        expect(File('${k.path}/chat.db-wal').lengthSync(), greaterThan(0));
        if (old != null) {
          for (final name in ['chat.db', 'journal.db']) {
            File('${k.path}/$name-shm').writeAsBytesSync(old);
          }
        }
        final again = open(k);
        expect([words(again), again.outbox.length, again.rebuilt], [['Only in the -wal so far', 'Mine'], 1, 0], reason: '${old?.length}');
        again.close();
      }
    });

    /// Runs [act], keeps the files as they are at each step, and opens each copy as after a kill.
    void each(void Function(ChatStore s) before, void Function(ChatStore s) act, void Function(ChatStore s, String step) check, {int atLeast = 3, List<String>? steps}) {
      final d = dir(), kills = <(String, Directory)>[];
      var on = false;
      var s = open(d, steps: steps, onStep: (name) {
        if (!on) return;
        final k = dir();
        copyAsKilled(d, k);
        kills.add((name, k));
      });
      before(s);
      on = true;
      act(s);
      on = false;
      s.close();
      expect(kills.length, greaterThanOrEqualTo(atLeast), reason: '${kills.map((k) => k.$1)}');
      for (final (name, k) in kills) {
        final again = open(k);
        check(again, name);
        again.close();
      }
    }

    test('P1, P2: Send was pressed: it is there, once, and still goes out', () {
      each((s) => s.savePage(page(club(), s)), (s) => s.send('g', 'Pressed'), (s, step) {
        expect(words(s), ['Pressed'], reason: step);
        expect(s.outbox.length, 1, reason: step);
      }, atLeast: 4);
    });

    test('P1, P2: a page is saved whole, and a page that comes again is not doubled', () {
      final srv = club();
      late Map<String, dynamic> p;
      each((s) {
        s.savePage(page(srv, s));
        for (var i = 0; i < 4; i++) {
          say(srv, 'bob', 'W$i');
        }
        p = page(srv, s);
      }, (s) => s.savePage(p), (s, step) {
        final no = s.numbers.single['no'] as int;
        expect(words(s).length, no, reason: '$step: the number told to the server fits what is saved');
        s.savePage(p);
        expect(words(s), ['W0', 'W1', 'W2', 'W3'], reason: step);
      }, atLeast: 6);
    });

    test('marking as sent, refusing, hiding', () {
      late String id;
      void before(ChatStore s) {
        s.savePage(page(club(), s));
        id = s.send('g', 'Mine');
      }

      each(before, (s) => s.sent(id, 1, 5), (s, step) => expect([s.message(id)!.state == 'sent', s.outbox.isEmpty], s.outbox.isEmpty ? [true, true] : [false, false], reason: step), atLeast: 2);
      each(before, (s) => s.refused(id, 'No'), (s, step) => expect([s.message(id)!.state, s.outbox], ['refused', isEmpty], reason: step), atLeast: 3);
      each(before, (s) => s.hide(id), (s, step) => expect([words(s), s.outbox], [isEmpty, isEmpty], reason: step), atLeast: 3);
    });

    test('a retry that was refused again isn\'t sent once more after a restart', () {
      final d = dir();
      var s = open(d);
      s.savePage(page(club(), s));
      final id = s.send('g', 'Mine');
      s.refused(id, 'No');
      s.again(id);
      s.refused(id, 'Still no');
      s.close();
      s = open(d);
      expect([s.message(id)!.state, s.message(id)!.why, s.outbox], ['refused', 'Still no', isEmpty]);
    });

    test('a chat that goes from this phone: all of it or nothing, and the rest stays', () {
      final srv = club()..group('h', 'Garden', ['amy', 'bob']);
      each((s) {
        s.savePage(page(srv, s));
        s.send('g', 'Goes');
        s.send('h', 'Stays');
        s.setNote('copied at', '0');
        s.copyIfDue();
      }, (s) => s.wipeChats(['g']), (s, step) {
        expect([for (final m in s.messages('h').where((m) => m.kind == 'text')) m.body], ['Stays'], reason: step);
        expect(words(s).contains('Goes'), s.group('g') != null, reason: step);
        s.wipeChats(['g']);
        expect([s.group('g'), s.messages('g'), s.outbox.length], [null, isEmpty, 1], reason: step);
      });
    });

    test('the daily copy', () {
      final srv = club();
      each((s) {
        s.savePage(page(srv, s));
        say(srv, 'bob', 'Kept');
        s.savePage(page(srv, s));
        s.send('g', 'Mine');
      }, (s) => s.copyIfDue(), (s, step) => expect(words(s), ['Kept', 'Mine'], reason: step), atLeast: 2);
    });

    test('an upgrade from this version to one two steps further keeps everything', () {
      final steps = [...ChatStore.versions, 'alter table messages add column stars integer not null default 0', 'create table odd(print text); update messages set stars = stars + 1'];
      final srv = club(), d = dir(), kills = <Directory>[];
      final s = open(d);
      s.savePage(page(srv, s));
      say(srv, 'bob', 'From version 1');
      s.savePage(page(srv, s));
      s.send('g', 'Mine');
      s.close();
      void check(Directory at) {
        final db = closeDbLater(sqlite3.open('${at.path}/chat.db'))..execute("pragma key = 'raw:$key'");
        expect(db.select('select stars from messages').map((r) => r['stars']), [1, 1], reason: 'each step ran once');
        expect(db.userVersion, ChatStore.versions.length + 2);
        db.close();
      }

      open(d, steps: steps, onStep: (_) {
        final k = dir();
        copyAsKilled(d, k);
        kills.add(k);
      }).close();
      check(d);
      expect(kills.length, greaterThan(5));
      for (final k in kills) {
        final again = open(k, steps: steps);
        expect(words(again), ['From version 1', 'Mine']);
        again.close();
        check(k);
      }
    });
  });

  group('damage', () {
    void spoil(File f, Random r) {
      final b = f.readAsBytesSync();
      for (var i = 0; i < 3; i++) {
        final at = r.nextInt(max(1, b.length ~/ 4096)) * 4096;
        for (var j = at; j < min(at + 4096, b.length); j++) {
          b[j] = r.nextInt(256);
        }
      }
      f.writeAsBytesSync(b, flush: true);
    }

    test('the database is put back from the copy and the journal: nothing is missing, nothing comes back', () {
      for (var seed = 0; seed < 12; seed++) {
        final r = Random(seed), d = dir(), srv = club();
        var s = open(d);
        s.savePage(page(srv, s));
        for (var i = 0; i < 60; i++) {
          say(srv, 'bob', 'Before $i', id: 'b$i');
        }
        s.savePage(page(srv, s));
        if (seed.isEven) s.copyIfDue();
        for (var i = 0; i < 20; i++) {
          say(srv, 'bob', 'After $i');
        }
        s.savePage(page(srv, s));
        s.hide('b3');
        final mine = s.send('g', 'Mine');
        s.sent(mine, 81, 7);
        s.close();
        final want = open(d).also((s) => s.close());
        expect(want.rebuilt, 0);
        spoil(File('${d.path}/chat.db'), r);
        File('${d.path}/open').writeAsStringSync(''); // the app was killed, so it looks closely
        s = open(d);
        expect(s.rebuilt, 1, reason: 'seed $seed');
        expect(openIn(d).where((f) => f.endsWith('(deleted)')), isEmpty, reason: 'the damaged file is let go');
        expect(words(s).length, 80, reason: 'seed $seed');
        expect(words(s).contains('Before 3'), isFalse);
        expect(s.message(mine)!.body, 'Mine');
        s.close();
      }
    });

    test('the journal is damaged: the chats don\'t need it', () {
      final d = dir(), srv = club();
      var s = open(d);
      s.savePage(page(srv, s));
      say(srv, 'bob', 'Safe');
      s.savePage(page(srv, s));
      s.close();
      File('${d.path}/journal.db').writeAsBytesSync(List.filled(9000, 7));
      s = open(d);
      s.send('g', 'And on');
      s.close();
      expect(words(open(d)), ['Safe', 'And on']);
    });

    test('a full phone: nothing is half saved and the server isn\'t told', () async {
      final srv = club(), s = open(dir()), api = FakeChatApi(srv, 'amy'), sync = ChatSync(s, api);
      await sync.sync();
      say(srv, 'bob', 'x' * 2000);
      s.testLimit(1); // no new page may be added to the file
      await sync.sync();
      expect([sync.problem, srv.chats['g']!.waiting.length], [contains('full'), 1]);
      s.testLimit(1 << 30);
      await sync.sync();
      expect([sync.problem, words(s).length, sync.offline], [null, 1, false]);
    });
  });

  group('the key', () {
    test('is made once and kept in the key store; the chats are the member\'s own', () async {
      final keys = FakeBox(), box = ChatBox(keys: keys, folder: () async => base);
      var o = await box.open('amy');
      o.store.savePage(page(club(), o.store));
      o.store.send('g', 'Hi');
      o.store.close();
      expect(keys.all.keys, ['amy']);
      expect(words((o = await box.open('amy')).store), ['Hi']);
      o.store.close();
      expect(closeLater((await box.open('bob')).store).groups, isEmpty);
    });

    test('the chat folder is left out of the phone\'s backups, before anything is written into it', () async {
      final hidden = <String>[], box = ChatBox(keys: FakeBox(), folder: () async => base, hide: (f) async => hidden.add('$f ${Directory('$f/amy').existsSync()}'));
      (await box.open('amy')).store.close();
      expect(hidden, ['${base.path}/chat false']);
      // On an iPhone the app asks the phone; a phone that can't do it doesn't stop chat.
      TestWidgetsFlutterBinding.ensureInitialized();
      final asked = <Object?>[], phone = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const files = MethodChannel('anchorclub/files');
      phone.setMockMethodCallHandler(files, (c) async => asked.add('${c.method} ${c.arguments}'));
      await keepOutOfBackups('/x/chat');
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await keepOutOfBackups('/x/chat');
      final said = FlutterError.onError;
      final told = <Object>[];
      FlutterError.onError = (d) => told.add(d.exception);
      phone.setMockMethodCallHandler(files, (c) async => throw PlatformException(code: 'files'));
      await keepOutOfBackups('/x/chat');
      FlutterError.onError = said;
      debugDefaultTargetPlatformOverride = null;
      phone.setMockMethodCallHandler(files, null);
      expect([asked, told.length], [['private /x/chat'], 1]);
    });

    test('a lost key: the chats are set aside, not deleted, and the member is told', () async {
      final keys = FakeBox(), box = ChatBox(keys: keys, folder: () async => base);
      (await box.open('amy')).store.close();
      keys.all.clear();
      final o = await box.open('amy');
      expect([o.lost, Directory('${base.path}/chat').listSync().length], [true, 2]);
      o.store.close();
      keys.all['amy'] = 'cd' * 32;
      final again = await box.open('amy');
      expect(again.lost, isTrue);
      again.store.close();
    });

    test('a key store that doesn\'t answer: no chat now, and nothing is touched', () async {
      final keys = FakeBox(), box = ChatBox(keys: keys, folder: () async => base);
      (await box.open('amy')).store.close();
      keys.broken = true;
      await expectLater(box.open('amy'), throwsA(isA<ChatNoKeyStore>()));
      keys.broken = false;
      final again = await box.open('amy');
      expect(again.lost, isFalse);
      again.store.close();
    });

    test('"Remove them" leaves nothing', () async {
      final keys = FakeBox(), box = ChatBox(keys: keys, folder: () async => base);
      (await box.open('amy')).store.close();
      await box.remove('amy');
      expect([keys.all, await box.has('amy')], [isEmpty, false]);
    });
  });

  group('with the server', () {
    test('a day in a group: send, receive, read, delete', () async {
      final srv = club();
      final a = ChatSync(open(dir()), FakeChatApi(srv, 'amy')), b = ChatSync(open(dir(), me: 'bob'), FakeChatApi(srv, 'bob'));
      await a.sync();
      await b.sync();
      final id = a.send('g', 'Hello Bob');
      await a.sync();
      await b.sync();
      expect([words(b.store), b.store.groups.single.unread, a.store.message(id)!.state, a.store.groups.single.unread], [['Hello Bob'], 1, 'sent', 0]);
      expect(srv.chats['g']!.waiting, isEmpty, reason: 'both have it');
      b.read('g');
      await b.sync();
      expect(srv.chats['g']!.people['bob']!.read, 1);
      expect(await a.deleteForAll(id), isNull);
      await b.sync();
      expect([words(a.store), words(b.store)], [['(deleted)'], ['(deleted)']]);
    });

    test('offline: everything waits, then goes once', () async {
      final srv = club(), api = FakeChatApi(srv, 'amy'), a = ChatSync(open(dir()), api);
      await a.sync();
      api.offline = true;
      final id = a.send('g', 'Tunnel');
      await a.sync();
      expect([a.offline, a.store.message(id)!.state], [true, 'waiting']);
      api.offline = false;
      await a.sync();
      expect([a.offline, a.store.message(id)!.state, srv.chats['g']!.facts.length], [false, 'sent', 1]);
    });

    test('the server stumbles over one message: the others go on', () async {
      final srv = club(), api = FakeChatApi(srv, 'amy'), a = ChatSync(open(dir()), api);
      await a.sync();
      final bad = a.store.send('g', 'Odd'), good = a.store.send('g', 'Fine');
      var pushes = 0;
      api.trouble = (when, fn) => when == 'before' && fn == 'chat_push' && ++pushes <= 3 ? throw const ChatTrouble() : null;
      for (var i = 0; i < 4; i++) {
        await a.sync();
      }
      expect([a.store.message(bad)!.state, a.store.message(good)!.state], ['refused', 'sent']);
    });

    test('chat turned off: nothing goes out, the chats can still be read, and it goes on afterwards', () async {
      final srv = club(), a = ChatSync(open(dir()), FakeChatApi(srv, 'amy'));
      await a.sync();
      srv.open = false;
      await a.sync();
      expect(a.state, ChatState.shut);
      final id = a.send('g', 'Later');
      await a.sync();
      expect(a.store.message(id)!.state, 'waiting');
      srv.open = true;
      await a.sync();
      await a.sync();
      expect([a.state, a.store.message(id)!.state], [ChatState.open, 'sent']);
    });

    test('a third phone, and a phone that was logged out', () async {
      final srv = club(), one = ChatSync(open(dir()), FakeChatApi(srv, 'amy'));
      await one.sync();
      await ChatSync(open(dir()), FakeChatApi(srv, 'amy'), phoneName: 'Tablet').sync();
      final three = ChatSync(open(dir()), FakeChatApi(srv, 'amy'));
      await three.sync();
      expect([three.state, three.phones.length], [ChatState.twoPhones, 2]);
      await one.sync();
      expect(await one.dropPhone(one.phones.firstWhere((p) => p['this'] != true)['id'] as String), isNull);
      await three.sync();
      expect(three.state, ChatState.open);
    });

    test('100 at a time, until all are there', () async {
      final srv = club()..pageSize = 7, a = ChatSync(open(dir()), FakeChatApi(srv, 'amy'));
      await a.sync();
      for (var i = 0; i < 50; i++) {
        say(srv, 'bob', '$i');
      }
      await a.sync();
      expect(words(a.store), [for (var i = 0; i < 50; i++) '$i']);
    });

    testWidgets('rings at once, looks every minute, waits longer after each failure, and rests in the back', (tester) async {
      final srv = club(), api = FakeChatApi(srv, 'amy'), a = ChatSync(open(dir()), api, random: Random(1));
      a.wake();
      await tester.pump();
      api.calls.clear();
      say(srv, 'bob', 'Ring');
      await tester.pump(const Duration(milliseconds: 1));
      expect(words(a.store), ['Ring']);
      api.calls.clear();
      await tester.pump(const Duration(seconds: 61));
      expect(api.calls, ['chat_pull']);
      api
        ..offline = true
        ..calls.clear();
      await tester.pump(const Duration(milliseconds: 59500));
      expect(api.calls.length, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(api.calls.length, 2);
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.calls.length, 2, reason: 'the second wait is longer');
      await tester.pump(const Duration(milliseconds: 2300));
      expect(api.calls.length, 3);
      a.sleep();
      api.calls.clear();
      await tester.pump(const Duration(minutes: 5));
      expect(api.calls, isEmpty);
    });
  });

  test('random stories: three phones, kills, lost answers, deletes, leaving and joining', () async {
    final wrong = <String>{};
    var kills = 0, lost = 0;
    for (var seed = 0; seed < 150; seed++) {
      final r = Random(seed), srv = club(), g = srv.chats['g']!;
      final who = ['gallen', 'amy', 'bob'], dirs = [for (final _ in who) dir()], out = <int>{}, everOut = <int>{};
      final phones = <ChatSync>[];
      late void Function(String) fault;
      var quiet = true;
      fault = (step) {
        if (!quiet && r.nextInt(22) == 0) throw _Killed(step);
      };
      ChatStore start(int i) => closeLater(ChatStore.open(dirs[i], key, who[i], now: () => clock, onStep: fault));
      ChatSync connect(int i) {
        final api = FakeChatApi(srv, who[i]);
        api.trouble = (when, fn) {
          if (!quiet && r.nextInt(12) == 0) {
            lost++;
            throw const ChatOffline();
          }
        };
        return ChatSync(start(i), api);
      }

      for (var i = 0; i < 3; i++) {
        phones.add(connect(i));
        await phones[i].sync();
      }
      final sent = <String, int>{}, newest = <String, String>{}, hidden = [<String>{}, <String>{}, <String>{}], deleted = <String>{};
      quiet = false;
      for (var step = 0; step < 50; step++) {
        final i = r.nextInt(3), p = phones[i];
        try {
          switch (r.nextInt(23)) {
            case < 7:
              if (!out.contains(i)) {
                final before = p.store.messages('g', limit: 999).map((m) => m.id).toSet();
                try {
                  sent[p.store.send('g', 'S$seed-$step')] = i;
                } on _Killed {
                  quiet = true;
                  final s = start(i); // the button was pressed, so it counts
                  final added = s.messages('g', limit: 999).map((m) => m.id).toSet().difference(before);
                  if (added.length != 1) wrong.add('pressed Send, and there are ${added.length}');
                  for (final id in added) {
                    sent[id] = i;
                  }
                  s.close();
                  quiet = false;
                  rethrow;
                }
              }
            case 7:
              final m = p.store.messages('g').where((m) => m.kind == 'text').toList();
              if (m.isNotEmpty) {
                final id = m[r.nextInt(m.length)].id;
                hidden[i].add(id);
                p.store.hide(id);
              }
            case 8:
              final m = p.store.messages('g').where((m) => m.sender == who[i] && m.state == 'sent' && m.goneBy == null).toList();
              if (m.isNotEmpty) {
                deleted.add(m.last.id);
                srv.delete(g, m.last.id, 'sender');
              }
            case 9:
              clock = clock.add(const Duration(days: 1));
              srv.now = clock.millisecondsSinceEpoch;
              p.store.copyIfDue();
            case 20 || 21 || 22:
              final m = p.store.messages('g').where((m) => m.kind == 'text' && m.sender == who[i] && m.state == 'sent' && m.goneBy == null && !deleted.contains(m.id)).toList();
              if (m.isNotEmpty && !out.contains(i)) {
                final id = m[r.nextInt(m.length)].id;
                srv.edit(g, id, who[i], newest[id] = 'E$seed-$step');
              }
            case 10 when i > 0:
              if (out.remove(i)) {
                srv.join(g, who[i]);
              } else {
                srv.leave(g, who[i], 'removed');
                out.add(i);
                everOut.add(i);
              }
            default:
              await p.sync();
          }
        } on _Killed {
          kills++;
          quiet = true;
          try {
            p.store.close();
          } catch (_) {}
          File('${dirs[i].path}/open').writeAsStringSync('');
          phones[i] = connect(i);
          quiet = false;
        }
      }
      quiet = true;
      for (var round = 0; round < 3; round++) {
        for (final p in phones) {
          for (final m in p.store.messages('g', limit: 999).where((m) => m.state == 'old')) {
            p.store.again(m.id);
          }
          await p.sync();
          await p.sync();
        }
      }
      for (var i = 0; i < 3; i++) {
        final s = phones[i].store, rows = {for (final m in s.messages('g', limit: 9999)) if (m.kind == 'text') m.id: m};
        if (rows.values.any((m) => hidden[i].contains(m.id))) wrong.add('a message deleted for me came back');
        if (rows.values.any((m) => deleted.contains(m.id) && m.body != null)) wrong.add('shows what was deleted for everyone');
        if (everOut.isEmpty) {
          for (final m in rows.values) {
            if (m.body != null && newest[m.id] != null && m.body != newest[m.id]) wrong.add('old words after an edit, seed $seed');
          }
        }
        final texts = rows.values.map((m) => m.body).whereType<String>().toList();
        if (texts.length != texts.toSet().length) wrong.add('a message shows twice');
        for (final e in sent.entries) {
          if (hidden.any((h) => h.contains(e.key))) continue;
          final here = rows[e.key];
          if (e.value == i && here == null) wrong.add('my own message is gone');
          if (e.value == i && here!.state == 'waiting') wrong.add('never sent, seed $seed');
          if (everOut.isEmpty && here == null) wrong.add('a message is missing on a phone, seed $seed');
          if (everOut.isEmpty && s.messages('g', limit: 9999).any((m) => m.kind == 'gap')) wrong.add('says that something is missing for nothing');
        }
        s.close();
      }
      if (g.waiting.isNotEmpty && out.isEmpty) wrong.add('the server still holds words everybody has');
      if (g.facts.keys.where(sent.containsKey).length > sent.length) wrong.add('sent twice');
    }
    expect(wrong, isEmpty);
    expect([kills > 200, lost > 200], [true, true], reason: '$kills kills, $lost lost answers');
  });
}

class _Killed implements Exception {
  _Killed(this.step);
  final String step;
}

extension<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}

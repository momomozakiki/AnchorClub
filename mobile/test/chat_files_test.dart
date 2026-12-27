import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:anchorclub_mobile/src/chat/chat_api.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';
import 'package:anchorclub_mobile/src/chat/chat_sync.dart';
import 'package:anchorclub_mobile/src/chat/file_kinds.dart';
import 'package:anchorclub_mobile/src/chat/file_make.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqlite3/sqlite3.dart';

import 'fake_chat_api.dart';
import 'stories.dart';
import 'temp_folder.dart';

/// Photos and documents on the phone (docs/chat.md sections 5, 7 and 9): real files in a real folder, the server is a stand-in.
/// "Killed" means: what lies on the disk at that moment is opened again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory base;
  final key = 'ab' * 32;
  var clock = DateTime(2026, 12, 26, 9), n = 0;
  setUp(() {
    base = Directory.systemTemp.createTempSync('files');
    clock = DateTime(2026, 12, 26, 9);
  });
  tearDown(() => deleteFolder(base));
  Directory dir() => Directory('${base.path}/d${n++}');
  ChatStore open(Directory d, {String me = 'amy', List<String>? steps, void Function(String)? onStep}) =>
      closeLater(ChatStore.open(d, key, me, steps: steps ?? ChatStore.versions, now: () => clock, onStep: onStep));

  FakeChatServer club() => FakeChatServer()
    ..person('gallen', 'Gallen', staff: true)
    ..person('amy', 'Amy')
    ..person('bob', 'Bob')
    ..group('g', 'Tea circle', ['gallen', 'amy', 'bob'])
    ..group('h', 'Garden', ['gallen', 'amy', 'bob']);
  final photo = Uint8List.fromList([0xff, 0xd8, 0xff, ...List.generate(3000, (i) => i * 7 % 251), 0xff, 0xd9]);
  final other = Uint8List.fromList([0xff, 0xd8, 0xff, ...List.generate(900, (i) => i * 5 % 241), 0xff, 0xd9]);
  Map<String, dynamic> about(Uint8List b, {String type = 'image/jpeg', String? name}) => {'print': ChatStore.printOf(b), 'type': type, 'size': b.length, 'w': 4, 'h': 3, 'preview': 'QUJD', 'name': ?name};
  Future<void> settle(ChatSync s) async {
    for (var i = 0; i < 4; i++) {
      await s.sync();
      await s.files.idle;
    }
  }

  ({ChatSync sync, FakeChatApi api, Directory dir}) phone(FakeChatServer srv, String who, {Directory? at, void Function(String)? onStep}) {
    final d = at ?? dir(), api = FakeChatApi(srv, who);
    return (sync: ChatSync(open(d, me: who, onStep: onStep), api), api: api, dir: d);
  }

  String share(ChatSync s, String chat, Uint8List b, {String type = 'image/jpeg', String body = '', String? name}) {
    s.store.keepFile(ChatStore.printOf(b), type, b);
    return s.sendFile(chat, about(b, type: type, name: name), body: body);
  }

  List<String> folder(Directory d) => Directory('${d.path}/files').existsSync() ? [for (final f in Directory('${d.path}/files').listSync()) f.uri.pathSegments.last] : [];

  // ---------- kinds

  Uint8List zip(List<String> names) {
    final out = BytesBuilder(), list = BytesBuilder();
    Uint8List head(String sign, int size, String name, Map<int, int> at16) {
      final d = ByteData(size);
      latin1.encode(sign).asMap().forEach((i, c) => d.setUint8(i, c));
      at16.forEach((at, v) => d.setUint16(at, v, Endian.little));
      return Uint8List.fromList([...d.buffer.asUint8List(), ...latin1.encode(name)]);
    }

    for (final x in names) {
      out.add(head('PK\x03\x04', 30, x, {26: x.length}));
      list.add(head('PK\x01\x02', 46, x, {28: x.length}));
    }
    final end = ByteData(22);
    latin1.encode('PK\x05\x06').asMap().forEach((i, c) => end.setUint8(i, c));
    end
      ..setUint16(10, names.length, Endian.little)
      ..setUint32(16, out.length, Endian.little);
    return Uint8List.fromList([...out.toBytes(), ...list.toBytes(), ...end.buffer.asUint8List()]);
  }

  group('what is a file chat takes', () {
    Uint8List t(String s) => Uint8List.fromList(utf8.encode(s));
    test('read from the bytes, not from a name', () {
      expect(typeOf(photo), 'image/jpeg');
      expect(typeOf(t('%PDF-1.7 ...')), 'application/pdf');
      expect(typeOf(t('Name,Points\nMei,5')), 'text/plain');
      expect(typeOf(t('金木水火土')), 'text/plain');
      expect(extensionOf(typeOf(zip(['[Content_Types].xml', 'word/document.xml']))!), 'docx');
      expect(extensionOf(typeOf(zip(['[Content_Types].xml', 'xl/workbook.xml']))!), 'xlsx');
      expect(extensionOf(typeOf(zip(['[Content_Types].xml', 'ppt/presentation.xml']))!), 'pptx');
    });
    test('refused: programs, archives, macros, old Office files, broken and empty ones', () {
      for (final (what, b) in [
        ('an app', zip(['AndroidManifest.xml', 'classes.dex'])),
        ('an archive', zip(['a.txt'])),
        ('macros', zip(['[Content_Types].xml', 'word/document.xml', 'word/vbaProject.bin'])),
        ('something hidden in a document', zip(['[Content_Types].xml', 'word/document.xml', 'word/embeddings/oleObject1.bin'])),
        ('a cut-off document', Uint8List.sublistView(zip(['[Content_Types].xml', 'word/document.xml']), 0, 60)),
        ('a program', Uint8List.fromList([0x4d, 0x5a, 0, 0, 1])),
        ('an old Word file', Uint8List.fromList([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1, 0])),
        ('a film', Uint8List.fromList([0, 0, 0, 0x18, ...latin1.encode('ftypmp42')])),
        ('nothing', Uint8List(0)),
      ]) {
        expect(typeOf(b), isNull, reason: what);
        expect(() => readyDocument(b, 'x.docx'), throwsA(isA<FileTrouble>()), reason: what);
      }
      expect(() => readyDocument(photo, 'x.pdf'), throwsA(isA<FileTrouble>()));
      expect(() => readyDocument(Uint8List(documentLimit + 1)..fillRange(0, documentLimit + 1, 65), 'x.txt'), throwsA(isA<FileTrouble>()));
    });
    test('a name to save under has no path, no tricks, and the ending of what it is', () {
      expect(saveName('../../etc/passwd', 'application/pdf'), 'etcpasswd.pdf');
      expect(saveName('invoice\u202efdp.exe', 'text/plain'), 'invoicefdp.txt');
      expect(saveName('Rules 2027.docx', typeOfExtension('docx')!), 'Rules 2027.docx');
      expect([saveName(null, 'image/png'), saveName('...', 'text/plain'), saveName('x' * 300, 'text/plain').length], ['AnchorClub photo.png', 'AnchorClub document.txt', 84]);
    });
  });

  group('making a photo ready', () {
    Uint8List jpeg(int w, int h, {bool gps = false}) {
      final i = img.Image(width: w, height: h);
      for (final p in i) {
        p.setRgb(p.x % 256, p.y % 256, (p.x * p.y) % 256);
      }
      if (gps) {
        i.exif.gpsIfd.setGpsLocation(latitude: 1.3, longitude: 103.8);
        i.exif.imageIfd.orientation = 6;
      }
      return img.encodeJpg(i, quality: 90);
    }

    testWidgets('small and without notes: the same bytes; with a place in it: made anew without', (tester) async {
      await tester.runAsync(() async {
        final plain = jpeg(800, 600);
        expect(hasNotes(plain, 'image/jpeg'), isFalse);
        final a = await readyPhoto(plain);
        expect(a.bytes, plain);
        expect([a.details['w'], a.details['h'], a.details['type'], a.details['print']], [800, 600, 'image/jpeg', ChatStore.printOf(plain)]);
        final preview = base64.decode(a.details['preview'] as String);
        expect([typeOf(preview), preview.length < 10000], ['image/jpeg', true]);

        final tagged = jpeg(800, 600, gps: true);
        expect(hasNotes(tagged, 'image/jpeg'), isTrue);
        final b = await readyPhoto(tagged);
        expect(hasNotes(b.bytes, 'image/jpeg'), isFalse);
        expect(img.decodeJpg(b.bytes)!.exif.gpsIfd.isEmpty, isTrue);
        // Turned the right way round, as the note said.
        expect([b.details['w'], b.details['h']], [600, 800]);
        expect(await readyPhoto(b.bytes).then((c) => c.bytes), b.bytes); // sent on: no second version
      });
    });
    testWidgets('large ones get smaller, a PNG without colour behind goes on white', (tester) async {
      await tester.runAsync(() async {
        final big = await readyPhoto(jpeg(3200, 1800));
        expect([big.details['w'], big.details['h'], big.bytes.length <= photoLimit], [1600, 900, true]);
        final png = img.encodePng(img.Image(width: 2000, height: 100, numChannels: 4));
        final p = await readyPhoto(png);
        expect(p.details['type'], 'image/jpeg');
        expect(img.decodeJpg(p.bytes)!.getPixel(5, 5).r, greaterThan(250));
        await expectLater(readyPhoto(Uint8List.fromList([1, 2, 3])), throwsA(isA<FileTrouble>()));
        final g = await readyGroupPicture(jpeg(900, 300));
        expect([img.decodeJpg(g)!.width, img.decodeJpg(g)!.height, g.length < 30000], [192, 192, true]);
      });
    });
    test('notes are found where they hide', () {
      final plain = jpeg(20, 20);
      expect(hasNotes(Uint8List.fromList([...plain, ...utf8.encode('GPS')]), 'image/jpeg'), isTrue);
      final png = img.encodePng(img.Image(width: 5, height: 5));
      expect(hasNotes(png, 'image/png'), isFalse);
      expect(hasNotes(img.encodePng(img.Image(width: 5, height: 5, textData: {'Where': 'home'})), 'image/png'), isTrue);
      expect(hasNotes(Uint8List.fromList([...png, 1, 2, 3]), 'image/png'), isTrue);
    });
  });

  test('locked with its own key: 28 bytes more, opens only with the key and only whole', () async {
    final a = await sealFile(photo, key), b = await sealFile(photo, key);
    expect([a.length, listEquals(a, b)], [photo.length + 28, false]);
    expect(await openFile(a, key), photo);
    expect(await openFile(a, 'cd' * 32), isNull);
    expect(await openFile(Uint8List.fromList([...a]..[50] ^= 1), key), isNull);
    expect(await openFile(Uint8List(5), key), isNull);
  });

  group('from phone to phone', () {
    test('a photo with words arrives, is told, and the server keeps nothing', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob'), g = phone(srv, 'gallen');
      for (final p in [a, b, g]) {
        await settle(p.sync);
      }
      final id = share(a.sync, 'g', photo, body: 'Look');
      expect(a.sync.store.file(id)!.here, isTrue);
      await settle(a.sync);
      expect([a.sync.store.message(id)!.state, a.sync.store.outbox], ['sent', isEmpty]);
      expect(srv.files.storage.values.single.length, photo.length + 28);
      expect(latin1.decode(srv.files.storage.values.single).contains(latin1.decode(photo.sublist(10, 60))), isFalse);
      await settle(b.sync);
      final m = b.sync.store.message(id)!, f = b.sync.store.file(id)!;
      expect([m.body, m.isUnknown, m.isPhoto, f.here, f.shape], ['Look', false, true, true, 4 / 3]);
      expect(f.file.readAsBytesSync(), photo);
      expect(folder(b.dir), ['${ChatStore.printOf(photo)}.jpg']);
      expect(srv.files.waiting, hasLength(1));
      await settle(g.sync);
      await settle(a.sync);
      expect([srv.files.waiting, srv.files.trash, srv.files.storage], [isEmpty, isEmpty, isEmpty]);
      expect(a.sync.store.group('g')!.newest!.id, id);
    });

    test('six chats bring one file: one copy (D4), fetched once (R8)', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob');
      for (final c in ['c3', 'c4', 'c5', 'c6']) {
        srv.group(c, c, ['gallen', 'amy', 'bob']);
      }
      await settle(a.sync);
      await settle(b.sync);
      final ids = [for (final c in ['g', 'h', 'c3', 'c4', 'c5', 'c6']) share(a.sync, c, photo)];
      await settle(a.sync);
      await settle(b.sync);
      expect([folder(a.dir).length, folder(b.dir).length, b.api.calls.where((c) => c == 'getFile').length], [1, 1, 1]);
      expect(ids.every((id) => b.sync.store.file(id)!.here), isTrue);
      expect(b.sync.store.myFiles.single.uses, hasLength(6));
      expect(srv.files.waiting.values.every((w) => !w.needs.contains(b.sync.store.phoneId)), isTrue);
    });

    test('words behind a file don\'t wait for it', () async {
      final srv = club(), a = phone(srv, 'amy');
      await settle(a.sync);
      final id = share(a.sync, 'g', photo);
      await a.sync.files.idle;
      a.api.trouble = (when, fn) => fn == 'putFile' ? throw const ChatOffline() : null;
      final id2 = share(a.sync, 'g', other), w = a.sync.send('g', 'Words');
      await settle(a.sync);
      expect([a.sync.store.message(id)!.state, a.sync.store.message(id2)!.state, a.sync.store.message(w)!.state], ['sent', 'waiting', 'sent']);
      a.api.trouble = null;
      await settle(a.sync);
      expect(a.sync.store.message(id2)!.state, 'sent');
    });

    test('lost answers: after the upload, after the push, after the fetch, after the ack', () async {
      for (final fn in ['chat_file_start', 'putFile', 'chat_push_file', 'chat_files', 'getFile', 'chat_file_ack', 'binFiles']) {
        for (final when in ['before', 'after']) {
          final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob');
          await settle(a.sync);
          await settle(b.sync);
          var times = 0;
          for (final p in [a, b]) {
            p.api.trouble = (w, f) => f == fn && w == when && times++ < 2 ? throw const ChatOffline() : null;
          }
          final id = share(a.sync, 'g', photo);
          await settle(a.sync);
          await settle(b.sync);
          await settle(a.sync);
          expect(times, greaterThan(0), reason: '$when $fn');
          expect([a.sync.store.message(id)!.state, b.sync.store.file(id)?.here], ['sent', true], reason: '$when $fn');
          expect(b.sync.store.messages('g').where((m) => m.kind == 'file'), hasLength(1), reason: '$when $fn');
          expect([srv.files.waiting.values.where((w) => w.needs.contains(b.sync.store.phoneId)), b.sync.store.filesToTell], [isEmpty, isEmpty], reason: '$when $fn');
        }
      }
    });

    test('a large document waits for a tap, a photo of somebody blocked doesn\'t come', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob');
      await settle(a.sync);
      await settle(b.sync);
      final pdf = Uint8List.fromList([...utf8.encode('%PDF-1.7'), ...Uint8List(byItself)]);
      final id = share(a.sync, 'g', pdf, type: 'application/pdf', name: 'Rules.pdf');
      await settle(a.sync);
      await settle(b.sync);
      expect([b.sync.store.file(id)!.state, b.sync.store.message(id)!.fileName], ['waiting', 'Rules.pdf']);
      expect(await b.sync.files.fetch(id), isNull);
      expect(b.sync.store.file(id)!.here, isTrue);
      srv.blocks['bob'] = {'amy'};
      await settle(b.sync);
      final p = share(a.sync, 'g', photo);
      await settle(a.sync);
      await settle(b.sync);
      expect(b.sync.store.file(p)!.state, 'waiting');
      srv.blocks['bob'] = {};
      await settle(b.sync);
      expect(b.sync.store.file(p)!.here, isTrue);
    });

    test('R9: another file than was sent is thrown away, and can be asked for', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob'), g = phone(srv, 'gallen');
      await settle(a.sync);
      await settle(b.sync);
      await settle(g.sync);
      final id = share(a.sync, 'g', photo);
      await settle(a.sync);
      final w = srv.files.waiting.values.single, good = srv.files.storage[w.path]!;
      srv.files.storage[w.path] = await sealFile(other, w.key!);
      await settle(b.sync);
      expect([b.sync.store.file(id)!.state, folder(b.dir)], ['missing', isEmpty]);
      srv.files.storage[w.path] = good;
      expect(await b.sync.files.fetch(id), isNull);
      expect(b.sync.store.file(id)!.here, isTrue);
    });

    test('ask again: the sender\'s phone brings it once more, for this phone only', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob');
      await settle(a.sync);
      await settle(b.sync);
      final id = share(a.sync, 'g', photo);
      await settle(a.sync);
      srv.files.expire(); // Bob was away for more than 14 days
      await settle(b.sync);
      expect(b.sync.store.file(id)!.state, 'missing');
      expect(await b.sync.files.fetch(id), isNull);
      expect(b.sync.store.file(id)!.state, 'asked');
      await settle(a.sync);
      expect(srv.files.waiting.values.single.needs, {b.sync.store.phoneId});
      await settle(b.sync);
      expect(b.sync.store.file(id)!.here, isTrue);
      // Erased by the sender meanwhile: they are asked once, not every minute.
      expect(b.sync.store.eraseFile(ChatStore.printOf(photo)), isTrue);
      expect([b.sync.store.file(id)!.state, folder(b.dir)], ['missing', isEmpty]);
      expect(a.sync.store.eraseFile(ChatStore.printOf(photo)), isTrue);
      await b.sync.files.fetch(id);
      await settle(a.sync);
      final asked = a.api.calls.where((c) => c == 'chat_file_give').length;
      await settle(a.sync);
      expect(a.api.calls.where((c) => c == 'chat_file_give').length, asked);
    });

    test('deleted: only the pointer goes (D5); a file that hasn\'t come isn\'t fetched for it', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob');
      await settle(a.sync);
      await settle(b.sync);
      final id = share(a.sync, 'g', photo);
      await settle(a.sync);
      await settle(b.sync);
      expect(await a.sync.deleteForAll(id), isNull);
      b.sync.hide(id);
      await settle(b.sync);
      expect([folder(b.dir).length, b.sync.store.myFiles.single.uses], [1, isEmpty]);
      final id2 = share(a.sync, 'g', other);
      await settle(a.sync);
      b.api.trouble = (w, f) => f == 'getFile' ? throw const ChatOffline() : null;
      await settle(b.sync);
      b.sync.hide(id2);
      b.api.trouble = null;
      await settle(b.sync);
      expect([folder(b.dir).length, srv.files.waiting], [1, isEmpty]);
    });

    test('F7: removed by the club, on every phone, whatever comes first; shared again it stays', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob'), print = ChatStore.printOf(photo);
      await settle(a.sync);
      await settle(b.sync);
      final id = share(a.sync, 'g', photo), id2 = share(a.sync, 'h', photo);
      await settle(a.sync);
      await settle(b.sync);
      a.api.offline = true;
      final waits = share(a.sync, 'g', photo);
      srv.files.remove(print);
      await settle(b.sync);
      for (final i in [id, id2]) {
        expect([b.sync.store.file(i)!.state, b.sync.store.file(i)!.preview], ['removed', null]);
      }
      expect([folder(b.dir), b.sync.store.myFiles], [isEmpty, isEmpty]);
      a.api.offline = false;
      await settle(a.sync);
      expect([a.sync.store.message(waits)!.state, a.sync.store.message(waits)!.why, folder(a.dir)], ['refused', 'Removed by the club.', isEmpty]); // P4
      final id3 = share(a.sync, 'g', photo);
      await settle(a.sync);
      await settle(b.sync);
      expect([b.sync.store.file(id3)!.here, b.sync.store.file(id)!.state, folder(b.dir).length], [true, 'removed', 1]);
      // A phone that was away for all of it.
      final g = phone(srv, 'gallen');
      await settle(g.sync);
      srv.files.remove(print, never: true);
      final id4 = share(a.sync, 'g', photo);
      await settle(a.sync);
      expect(a.sync.store.message(id4)!.state, 'refused');
      await settle(b.sync);
      expect(folder(b.dir), isEmpty);
    });

    test('removed by the club in the middle of an upload, an answer or a report: nothing goes up, and the phone doesn\'t say it is full', () async {
      final print = ChatStore.printOf(photo);
      for (final fn in ['chat_file_start', 'chat_file_give', 'chat_report_file_start']) {
        final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob');
        await settle(a.sync);
        await settle(b.sync);
        if (fn == 'chat_file_give') {
          final id = share(a.sync, 'g', photo);
          await settle(a.sync);
          srv.files.expire();
          await settle(b.sync);
          await b.sync.files.fetch(id);
        }
        var removed = 0;
        a.api.trouble = (when, f) {
          if (when == 'after' && f == fn && removed++ == 0) a.sync.store.applyRemovals([{'no': 1, 'print': print}]);
        };
        a.api.calls.clear();
        if (fn == 'chat_report_file_start') {
          a.sync.store.keepFile(print, 'image/jpeg', photo);
          final id = a.sync.store.sendFile('g', about(photo));
          expect(await a.sync.files.report('r', id), isNull);
        } else {
          final id = fn == 'chat_file_start' ? share(a.sync, 'g', photo) : null;
          await settle(a.sync);
          if (id != null) expect([a.sync.store.message(id)!.state, a.sync.store.message(id)!.why], ['refused', 'Removed by the club.']);
        }
        expect([removed > 0, a.api.calls.contains('putFile'), a.sync.files.full, folder(a.dir)], [true, false, false, isEmpty], reason: fn);
      }
    });

    test('a photo waits while nobody can write: the server is asked once a look, not without end; afterwards it goes', () async {
      for (final (why, stop, go) in <(String, void Function(FakeChatServer), void Function(FakeChatServer))>[
        ('paused', (s) => s.paused = true, (s) => s.paused = false),
        ('stopped', (s) => s.stops['amy'] = 'Rude', (s) => s.stops.clear()),
        ('rules', (s) => s.rules = {'rev': 1, 'text': 'Be kind'}, (s) => s.agreed.add('amy')),
      ]) {
        final srv = club(), a = phone(srv, 'amy');
        await settle(a.sync);
        stop(srv);
        a.api.calls.clear();
        final id = share(a.sync, 'g', photo);
        await a.sync.files.idle;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect([a.api.calls, a.sync.store.message(id)!.state], [['chat_file_start'], 'waiting'], reason: why);
        await a.sync.sync();
        await a.sync.files.idle;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(a.api.calls.where((c) => c == 'chat_file_start').length, 2, reason: why);
        go(srv);
        await settle(a.sync);
        expect(a.sync.store.message(id)!.state, 'sent', reason: why);
      }
    });

    test('F10: removals reach a phone that can\'t use chat', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob');
      await settle(a.sync);
      await settle(b.sync);
      final id = share(a.sync, 'g', photo);
      await settle(a.sync);
      await settle(b.sync);
      srv.open = false;
      srv.files.remove(ChatStore.printOf(photo));
      await settle(b.sync);
      expect([b.sync.state, b.sync.store.file(id)!.state, folder(b.dir)], [ChatState.shut, 'removed', isEmpty]);
    });

    test('a group\'s picture stays on the phones, the quiet one shows no line', () async {
      final srv = club(), a = phone(srv, 'amy');
      await settle(a.sync);
      expect(a.sync.store.group('g')!.picture, isNull);
      await a.sync.act('chat_picture', {'chat': 'g', 'id': ChatStore.newId(), 'picture': base64.encode(other), 'quiet': false});
      await a.sync.act('chat_picture', {'chat': 'g', 'id': ChatStore.newId(), 'picture': base64.encode(photo), 'quiet': true});
      expect(a.sync.store.group('g')!.picture, photo);
      expect([for (final m in a.sync.store.messages('g')) m.body], ['Amy changed the group\'s picture']);
      expect(a.sync.store.messages('g').single.data, {'what': 'picture'});
    });

    test('the switch off: what was sent still arrives', () async {
      final srv = club(), a = phone(srv, 'amy'), b = phone(srv, 'bob');
      await settle(a.sync);
      await settle(b.sync);
      final id = share(a.sync, 'g', photo);
      await settle(a.sync);
      srv.files.on = false;
      await settle(b.sync);
      final no = share(a.sync, 'g', other);
      await settle(a.sync);
      expect([b.sync.store.file(id)!.here, a.sync.store.message(no)!.state, a.sync.store.message(no)!.why], [true, 'refused', 'Photos and documents are turned off right now.']);
    });

    test('evidence for a report names the file and its kind', () async {
      final srv = club(), a = phone(srv, 'amy');
      await settle(a.sync);
      final id = share(a.sync, 'g', photo, name: 'x.jpg');
      await settle(a.sync);
      expect(a.sync.store.evidence(id)!.single, containsPair('type', 'image/jpeg'));
    });
  });

  group('killed at every step', () {
    void each(void Function(ChatStore s) before, void Function(ChatStore s) act, void Function(ChatStore s, String step, Directory d) check, {int atLeast = 3}) {
      final d = dir(), kills = <(String, Directory)>[];
      var on = false;
      final s = open(d, onStep: (name) {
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
        check(again, name, k);
        again.close();
      }
    }

    void joined(ChatStore s) {
      final srv = club();
      srv.answer(s.me, 'chat_phone_add', {'phone': s.phoneId, 'phone_name': 'P'});
      s.savePage(jsonDecode(jsonEncode(srv.answer(s.me, 'chat_pull', {'phone': s.phoneId, 'have': s.numbers}))) as Map<String, dynamic>);
    }

    final print = ChatStore.printOf(photo);
    test('P1: a file is there whole, with its note, or not at all', () {
      each(joined, (s) => s.keepFile(print, 'image/jpeg', photo), (s, step, d) {
        final names = folder(d);
        expect(names.length == s.myFiles.length, isTrue, reason: step);
        if (names.isNotEmpty) expect(File('${d.path}/files/${names.single}').readAsBytesSync(), photo, reason: step);
        expect(Directory('${d.path}/tmp').existsSync(), isFalse, reason: step);
      }, atLeast: 4);
    });
    test('P1, P2: Send was pressed: message, pointer, key and file are there, once', () {
      each((s) {
        joined(s);
        s.keepFile(print, 'image/jpeg', photo);
      }, (s) => s.sendFile('g', about(photo), body: 'Look'), (s, step, d) {
        expect(s.uploads.single.message.body, 'Look', reason: step);
        expect(s.file(s.uploads.single.message.id)!.here, isTrue, reason: step);
      }, atLeast: 4);
    });
    test('P5: erasing is finished at the next start', () {
      each((s) {
        joined(s);
        s.keepFile(print, 'image/jpeg', photo);
      }, (s) => s.eraseFile(print), (s, step, d) => expect([folder(d).length, s.myFiles.length], folder(d).isEmpty ? [0, 0] : [1, 1], reason: step), atLeast: 3);
    });
    test('P5, P6: a removal is done once and whole', () {
      each((s) {
        joined(s);
        s.keepFile(print, 'image/jpeg', photo);
        final id = s.sendFile('g', about(photo));
        s.sent(id, 1, 1, rn: 0);
      }, (s) => s.applyRemovals([{'no': 1, 'print': print}]), (s, step, d) {
        expect([folder(d), s.removedUpTo, s.myFiles], [isEmpty, 1, isEmpty], reason: step);
      }, atLeast: 4);
    });
    test('P4: a file that waits to go out can\'t be erased', () {
      final s = open(dir());
      joined(s);
      s.keepFile(print, 'image/jpeg', photo);
      s.sendFile('g', about(photo));
      expect(s.eraseFile(print), isFalse);
    });

    test('the check at start: a file that is gone, one of another size, one without a note', () {
      final d = dir();
      var s = open(d);
      joined(s);
      s.keepFile(print, 'image/jpeg', photo);
      s.keepFile(ChatStore.printOf(other), 'image/jpeg', other);
      s.close();
      File('${d.path}/files/$print.jpg').writeAsBytesSync([1, 2]);
      File('${d.path}/files/${ChatStore.printOf(other)}.jpg').deleteSync();
      final third = Uint8List.fromList([...other, 1]);
      File('${d.path}/files/${ChatStore.printOf(third)}.jpg').writeAsBytesSync(third);
      File('${d.path}/files/${'0' * 64}.jpg').writeAsBytesSync([5]); // not what its name says
      s = open(d);
      expect([for (final f in s.myFiles) f.print], [ChatStore.printOf(third)]);
      expect(folder(d), contains('$print.jpg.damaged'));
    });

    test('the database is lost: from the copy and the journal, the files find their messages again', () {
      final d = dir();
      var s = open(d);
      joined(s);
      s.copyIfDue();
      s.keepFile(print, 'image/jpeg', photo);
      final id = s.sendFile('g', about(photo), body: 'Look');
      s.close();
      for (final e in ['', '-wal', '-shm']) {
        final f = File('${d.path}/chat.db$e');
        if (f.existsSync()) f.writeAsBytesSync(List.filled(5000, 7));
      }
      s = open(d);
      expect([s.rebuilt, s.message(id)!.body, s.file(id)!.here, s.uploads.length], [1, 'Look', true, 1]);
    });
  });

  test('from version 1: every message is kept, and a file it didn\'t understand can be fetched; killed at every step', () {
    final srv = club(), d = dir(), kills = <Directory>[];
    var s = open(d, steps: [ChatStore.versions.first]);
    srv.answer('amy', 'chat_phone_add', {'phone': s.phoneId, 'phone_name': 'P'});
    srv.put(srv.chats['g']!, 'w', 'bob', 'text', 'Words', salt: '00');
    srv.put(srv.chats['g']!, 'f', 'bob', 'later', 'Look', salt: '00', data: {...about(photo), 'rn': 0});
    srv.put(srv.chats['g']!, 'odd', 'bob', 'later', '', salt: '00', data: {'later': true});
    s.savePage(jsonDecode(jsonEncode(srv.answer('amy', 'chat_pull', {'phone': s.phoneId, 'have': const <Object>[]}))) as Map<String, dynamic>);
    s.close();
    // As an app of that version would have kept it.
    sqlite3.open('${d.path}/chat.db')
      ..execute("pragma key = 'raw:$key'")
      ..execute("update messages set kind = 'file' where kind = 'later'")
      ..close();
    void check(ChatStore s) {
      expect([for (final m in s.messages('g')) m.body], ['Words', 'Look', '']);
      expect([s.file('f')!.state, s.file('f')!.print, s.file('odd')], ['waiting', ChatStore.printOf(photo), null]);
    }

    s = open(d, onStep: (_) {
      final k = dir();
      copyAsKilled(d, k);
      kills.add(k);
    });
    check(s);
    s.close();
    expect(kills.length, greaterThan(4));
    for (final k in kills) {
      final again = open(k);
      check(again);
      again.close();
    }
  });

  stories('random stories with files: kills, lost answers, removals, erasing; in the end every phone has what it should',
      seeds: 60, each: 5, kills: 10, lost: 20, story: (seed, log) async {
    final report = FlutterError.onError;
    FlutterError.onError = (e) => e.exception is _Killed ? log.kills++ : report?.call(e); // a stop while a file moves
    try {
      final pictures = [for (var i = 0; i < 4; i++) Uint8List.fromList([0xff, 0xd8, 0xff, ...List.generate(40 + i, (k) => (k * 3 + i) % 256), 0xff, 0xd9])];
      final r = Random(seed), srv = club(), who = ['gallen', 'amy', 'bob'], dirs = [for (final _ in who) dir()];
      var quiet = true;
      void fault(String step) {
        // The club may remove a photo while it is on its way up.
        if (step == 'file deleted' && openIn(base).any((f) => f.endsWith('.jpg (deleted)'))) log.wrong('a file was deleted while it was open');
        if (!quiet && r.nextInt(30) == 0) throw _Killed(step);
      }

      ChatSync connect(int i) {
        final p = phone(srv, who[i], at: dirs[i], onStep: fault);
        p.api.trouble = (when, fn) {
          if (!quiet && r.nextInt(12) == 0) {
            log.lost++;
            throw const ChatOffline();
          }
        };
        return p.sync;
      }

      final phones = [for (var i = 0; i < 3; i++) connect(i)];
      for (final p in phones) {
        await settle(p);
      }
      quiet = false;
      for (var step = 0; step < 40; step++) {
        final i = r.nextInt(3), p = phones[i], what = r.nextInt(12);
        if (!log.at('step $step, ${who[i]} does $what')) return;
        try {
          switch (what) {
            case < 4:
              share(p, r.nextBool() ? 'g' : 'h', pictures[r.nextInt(4)], body: 'S$seed-$step');
            case 4:
              if (p.store.myFiles.isNotEmpty) p.store.eraseFile(p.store.myFiles[r.nextInt(p.store.myFiles.length)].print);
            case 5 when r.nextInt(3) == 0:
              srv.files.remove(ChatStore.printOf(pictures[r.nextInt(4)]));
            case 6:
              p.store.copyIfDue();
              clock = clock.add(const Duration(hours: 13));
              srv.now = clock.millisecondsSinceEpoch;
            case 7:
              final m = p.store.messages('g').where((m) => m.kind == 'file').toList();
              if (m.isNotEmpty) p.store.hide(m[r.nextInt(m.length)].id);
            default:
              await p.sync();
              await p.files.idle;
          }
        } on _Killed {
          log.kills++;
          quiet = true;
          log.at('step $step, ${who[i]} was killed doing $what');
          await p.files.idle;
          if (!log.at('step $step, ${who[i]} starts again')) return;
          p.dispose();
          try {
            p.store.close();
          } catch (_) {}
          if (r.nextInt(6) == 0) File('${dirs[i].path}/chat.db').writeAsBytesSync(List.filled(3000, 1));
          phones[i] = connect(i);
          quiet = false;
        }
        if (seed.isOdd) await Future<void>.delayed(Duration.zero);
      }
      quiet = true;
      for (var i = 0; i < 3; i++) {
        if (!log.at('the end, ${who[i]} starts again')) return;
        await phones[i].files.idle;
        phones[i].dispose();
        try {
          phones[i].store.close();
        } catch (_) {}
        phones[i] = connect(i);
        for (final m in [...phones[i].store.messages('g'), ...phones[i].store.messages('h')]) {
          if (m.state == 'old') phones[i].store.again(m.id);
        }
      }
      for (var k = 0; k < 2; k++) {
        for (var i = 0; i < 3; i++) {
          if (!log.at('the end, ${who[i]} settles')) return;
          await settle(phones[i]);
        }
      }
      for (var i = 0; i < 3; i++) {
        final s = phones[i].store, d = dirs[i], names = folder(d).toSet();
        final here = {for (final f in s.myFiles) '${f.print}.jpg'};
        if (!setEquals(names, here)) log.wrong('folder and notes differ on ${who[i]}: $names $here');
        for (final f in names) {
          if (ChatStore.printOf(File('${d.path}/files/$f').readAsBytesSync()) != f.split('.').first) log.wrong('a damaged file');
        }
        for (final chat in ['g', 'h']) {
          final bodies = [for (final m in s.messages(chat, limit: 999)) if (m.kind == 'file' && m.goneBy == null) m.body];
          if (bodies.toSet().length != bodies.length) log.wrong('doubled');
          for (final m in s.messages(chat, limit: 999).where((m) => m.kind == 'file' && m.goneBy == null)) {
            final f = s.file(m.id);
            if (f == null) {
              log.wrong('no pointer on ${who[i]} for ${m.body}, ${m.state}, ${m.data}');
            } else if (f.state == 'waiting' || f.state == 'asked') {
              log.wrong('${who[i]} still waits (${f.state}) for ${m.body}');
            }
          }
        }
        if (s.uploads.isNotEmpty || s.filesToTell.isNotEmpty) log.wrong('something is left to do on ${who[i]}');
      }
      srv.files.sweep(); // a day later: uploads that nobody finished
      if (srv.files.waiting.isNotEmpty) log.wrong('the server still keeps ${srv.files.waiting.length}');
      if (srv.files.storage.length > srv.files.trash.length) log.wrong('an object nobody knows');
      for (final p in phones) {
        p.dispose();
        p.store.close();
      }
    } finally {
      FlutterError.onError = report;
    }
  });

  test('the encrypted store still holds no words about a file in the open', () {
    final d = dir(), s = open(d);
    s.keepFile(ChatStore.printOf(photo), 'image/jpeg', photo);
    s.sendFile('g', about(photo, name: 'secret-plan.pdf'));
    final all = d.listSync().whereType<File>().map((f) => latin1.decode(f.readAsBytesSync())).join();
    expect(all.contains('secret-plan'), isFalse);
    expect(closeDbLater(sqlite3.openInMemory()).select('select 1').length, 1);
  });
}

class _Killed implements Exception {
  _Killed(this.step);
  final String step;
}

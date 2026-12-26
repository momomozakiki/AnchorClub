import 'dart:convert';
import 'dart:io';

import 'package:anchorclub_mobile/src/chat/chat_hub.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';
import 'package:anchorclub_mobile/src/chat/chat_sync.dart';
import 'package:anchorclub_mobile/src/news_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_screens_test.dart' show FakeAlerts, FakeLock, TestBox;
import 'fake_api.dart';
import 'fake_chat_api.dart';
import 'harness.dart';
import 'layout_test.dart' show smallPhone;

/// Editing, names with @ and the pinned message (stage 21, docs/chat-more.md) in the app.
void main() {
  late Directory dir;
  late FakeChatServer server;
  late FakeGroup g;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('more');
    server = FakeChatServer()
      ..more = true
      ..now = DateTime.now().millisecondsSinceEpoch
      ..person('gallen', 'Gallen', staff: true)
      ..person('amy', 'Amy')
      ..person('bob', 'Bob')
      ..person('five', 'Bob Five');
    g = server.group('g', 'Tea circle', ['gallen', 'amy', 'bob', 'five']);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('on the phone', () {
    late ChatStore s;
    var clock = DateTime.now();
    Directory at(String n) => Directory('${dir.path}/$n');
    ChatStore open(Directory d, {String me = 'amy', List<String> steps = ChatStore.versions, void Function(String)? onStep}) => ChatStore.open(d, 'ab' * 32, me, steps: steps, now: () => clock, onStep: onStep);
    Future<ChatSync> phone(String me, [ChatStore? store]) async {
      final p = ChatSync(store ?? open(at(me), me: me), FakeChatApi(server, me));
      addTearDown(() {
        p.dispose();
        p.store.close();
      });
      await p.sync();
      return p;
    }

    setUp(() => clock = DateTime.now());

    test('an edit reaches a phone that was away, and one that had the message; in its place, once', () async {
      final amy = await phone('amy'), bob = await phone('bob'), far = await phone('gallen');
      final id = amy.send('g', 'Tee');
      await amy.sync();
      await bob.sync();
      final e = ChatStore.newId();
      for (var i = 0; i < 2; i++) {
        expect(await amy.edit(id, 'Tea', id: e, salt: '11'), isNull);
      }
      server.put(g, 'x', 'bob', 'text', 'After', salt: '00');
      for (final p in [amy, bob, far]) {
        await p.sync();
        expect([for (final m in p.store.messages('g')) if (m.kind == 'text') (m.body, m.edited)], [('Tea', true), ('After', false)]);
      }
      expect(far.store.group('g')!.unread, 2);
      server.now += 16 * 60 * 1000;
      expect(await amy.edit(id, 'Late', id: ChatStore.newId(), salt: '11'), contains('15 minutes'));
    });

    test('a report brings the words of now and of before; they go after 30 days', () async {
      final bob = await phone('bob'), amy = await phone('amy');
      final id = bob.send('g', 'You fool');
      await bob.sync();
      await amy.sync();
      await bob.edit(id, 'You star', id: ChatStore.newId(), salt: '11');
      await bob.edit(id, 'You sun', id: ChatStore.newId(), salt: '22');
      await amy.sync();
      final x = amy.store.evidence(id)!.singleWhere((e) => e['id'] == id);
      expect([x['body'], x['salt'], (x['first'] as Map)['body']], ['You sun', '22', 'You fool']);
      expect(jsonEncode([for (final m in amy.store.messages('g')) m.body]), isNot(contains('fool')));
      amy.store.close();
      clock = clock.add(const Duration(days: 31));
      final again = open(at('amy'));
      expect(again.evidence(id)!.singleWhere((e) => e['id'] == id).containsKey('first'), isFalse);
      again.close();
      amy.store = open(at('amy'));
    });

    test('odd edits change nothing: by somebody else, of a deleted one, of one that isn\'t here, without words', () async {
      final amy = await phone('amy');
      server
        ..put(g, 'm', 'bob', 'text', 'Mine', salt: '00')
        ..put(g, 'f', 'bob', 'poll', 'Newer', salt: '00')
        ..edit(g, 'm', 'gallen', 'Not mine')
        ..edit(g, 'nowhere', 'bob', 'x')
        ..edit(g, 'f', 'bob', 'x')
        ..put(g, 'e1', 'bob', 'system', null, data: {'what': 'edit', 'of': 'm'})
        ..put(g, 'e2', 'bob', 'system', null, data: {'what': 'edit', 'of': 7, 'body': [], 'salt': null})
        ..put(g, 'e3', 'gallen', 'system', null, data: {'what': 'pin', 'of': 7, 'body': []})
        ..put(g, 'm2', 'bob', 'text', 'Odd names', salt: '00', data: {'mentions': [1, null, {'id': 5}, 'amy']})
        ..put(g, 'm3', 'bob', 'text', 'Odd too', salt: '00', data: ['mentions']);
      await amy.sync();
      expect([for (final m in amy.store.messages('g')) if (m.kind == 'text') m.body], ['Mine', 'Odd names', 'Odd too']);
      expect([amy.store.pinned('g'), amy.store.group('g')!.named, amy.store.message('m2')!.mentions], [null, false, isEmpty]);
      server.delete(g, 'm', 'sender');
      server.edit(g, 'm', 'bob', 'Back again');
      await amy.sync();
      expect(amy.store.message('m')!.body, isNull);
    });

    test('killed at every step of a page with an edit and a pin, and the database lost: the newest words', () async {
      final d = at('amy'), kills = <Directory>[];
      var on = false;
      s = open(d, onStep: (_) {
        if (!on) return;
        final k = Directory('${dir.path}/kill${kills.length}')..createSync();
        for (final f in d.listSync().whereType<File>()) {
          f.copySync('${k.path}/${f.uri.pathSegments.last}');
        }
        kills.add(k);
      });
      final amy = await phone('amy', s);
      server.put(g, 'm', 'bob', 'text', 'Old', salt: '00');
      await amy.sync();
      server
        ..edit(g, 'm', 'bob', 'New')
        ..put(g, 'p', 'gallen', 'system', 'Gallen pinned a message', data: {'what': 'pin', 'of': 'm', 'by': 'bob', 'at': 5, 'body': 'New', 'salt': '00'});
      g
        ..pin = 'm'
        ..rev += 1;
      on = true;
      await amy.sync();
      on = false;
      expect(kills.length, greaterThan(4));
      for (final k in kills) {
        final p = ChatSync(open(k), FakeChatApi(server, 'amy'));
        await p.sync();
        expect([p.store.message('m')!.body, p.store.pinned('g')?.words, p.store.messages('g').where((m) => m.kind == 'text').length], ['New', 'New', 1], reason: k.path);
        p
          ..dispose()
          ..store.close();
        File('${k.path}/chat.db').writeAsBytesSync(List.filled(3000, 7));
        final again = open(k);
        expect([again.message('m')!.body, again.pinned('g')?.words, again.rebuilt], ['New', 'New', 1]);
        again.close();
      }
    });

    test('from version 4: every message stays, then an edit works', () async {
      final d = at('amy');
      s = open(d, steps: ChatStore.versions.sublist(0, 4));
      server.more = false;
      final old = ChatSync(s, FakeChatApi(server, 'amy'));
      await old.sync();
      server.put(g, 'm', 'bob', 'text', 'Old', salt: '00');
      await old.sync();
      old.dispose();
      s.close();
      server.more = true;
      final amy = await phone('amy');
      expect(amy.store.message('m')!.body, 'Old');
      server.edit(g, 'm', 'bob', 'New');
      await amy.sync();
      expect(amy.store.message('m')!.body, 'New');
    });

    test('somebody who was added later has the pinned words from the phone that added them', () async {
      final gallen = await phone('gallen');
      server.person('mei', 'Mei');
      final id = gallen.send('g', 'We meet on Friday');
      await gallen.sync();
      expect(await gallen.pin('g', id), isNull);
      server.join(g, 'mei');
      final mei = await phone('mei');
      expect(mei.store.pinned('g'), isNull);
      expect(await gallen.pin('g', id, quiet: true), isNull);
      await mei.sync();
      expect([mei.store.pinned('g')!.words, mei.store.pinned('g')!.salt, mei.store.messages('g').where((m) => m.kind == 'system')], ['We meet on Friday', isNotNull, isEmpty]);
      await gallen.edit(id, 'We meet on Sunday', id: ChatStore.newId(), salt: '33');
      await mei.sync();
      expect([mei.store.pinned('g')!.words, mei.store.pinned('g')!.salt], ['We meet on Sunday', '33']);
      server.delete(g, id, 'sender');
      await mei.sync();
      await gallen.sync();
      expect([mei.store.pinned('g'), gallen.store.pinned('g')], [null, null]);
    });
  });

  test('names in words: the longest first, and signs in a name do no harm', () {
    expect(nameParts('Hi @Bob Five and @Bob, a@b', ['Bob', 'Bob Five']), [('Hi ', false), ('@Bob Five', true), (' and ', false), ('@Bob', true), (', a@b', false)]);
    expect(nameParts('@A.(x)* and @Ax', ['A.(x)*']), [('@A.(x)*', true), (' and @Ax', false)]);
  });

  group('screens', () {
    late ChatHub hub;
    late FakeChatApi api;
    Future<void> start0(WidgetTester tester, {bool staff = false}) async {
      final auth = FakeAuth(signedIn: true)..member = staff ? 'gallen' : 'amy';
      api = FakeChatApi(server, auth.member);
      hub = ChatHub(api, member: () => auth.memberId, box: TestBox(dir), lock: FakeLock(), phoneAlerts: FakeAlerts());
      addTearDown(hub.dispose);
      await start(
          tester,
          FakePointsApi()
            ..isAdmin = staff
            ..permissions = ['points.send', 'chat.use', if (staff) ...['chat.open_groups', 'chat.moderate']],
          auth: auth,
          chat: hub);
      await tapKey(tester, 'bar-chat');
      await tapKey(tester, 'chat-understand');
    }

    Future<void> news(WidgetTester tester) async {
      await hub.sync!.sync();
      await tester.pumpAndSettle();
    }

    Future<String> write(WidgetTester tester, String words) async {
      await tester.enterText(find.byKey(const Key('message')), words);
      await tester.pump();
      await tapKey(tester, 'send-message');
      return hub.store!.messages('g').last.id;
    }

    String box(WidgetTester tester) => tester.widget<TextField>(find.byKey(const Key('message'))).controller!.text;

    testWidgets('edit: the box brings the words, what was typed before comes back, and it says edited', (tester) async {
      await start0(tester);
      await tapKey(tester, 'group-g');
      final id = await write(tester, 'Tee');
      await tester.enterText(find.byKey(const Key('message')), 'Half a thought');
      await tapKey(tester, 'menu-$id');
      await tapKey(tester, 'do-edit');
      expect([box(tester), find.text('Editing your message').evaluate().length], ['Tee', 1]);
      // No connection: it says so, and the words stay.
      api.offline = true;
      await tester.enterText(find.byKey(const Key('message')), 'Tea');
      await tester.pump();
      await tapKey(tester, 'edit-save');
      expect(find.textContaining('Couldn\'t reach AnchorClub'), findsOneWidget);
      expect(box(tester), 'Tea');
      api.offline = false;
      await tester.pump(const Duration(seconds: 6)); // the line about the connection goes
      await tester.pumpAndSettle();
      await tapKey(tester, 'edit-save');
      expect(find.text('Tea', findRichText: true), findsOneWidget);
      expect(find.textContaining(', edited'), findsOneWidget);
      expect(box(tester), 'Half a thought');
      expect(find.byKey(const Key('edit-save')), findsNothing);
      // Stopped in the middle: nothing changes.
      await tapKey(tester, 'menu-$id');
      await tapKey(tester, 'do-edit');
      await tester.enterText(find.byKey(const Key('message')), 'Something else');
      await tapKey(tester, 'edit-stop');
      expect([box(tester), hub.store!.message(id)!.body], ['Half a thought', 'Tea']);
    });

    testWidgets('no edit for another person\'s message, an old one, or while it is off', (tester) async {
      await start0(tester);
      server.now -= 20 * 60 * 1000;
      server.put(g, 'b', 'bob', 'text', 'From Bob', salt: '00');
      await news(tester);
      await tapKey(tester, 'group-g');
      final id = await write(tester, 'Old one');
      for (final m in ['b', id]) {
        await tapKey(tester, 'menu-$m');
        expect(find.byKey(const Key('do-edit')), findsNothing);
        expect(find.byKey(const Key('do-pin')), findsNothing);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
      }
      server
        ..now += 20 * 60 * 1000
        ..more = false;
      await news(tester);
      final now = await write(tester, 'New one');
      await tapKey(tester, 'menu-$now');
      expect(find.byKey(const Key('do-edit')), findsNothing);
    });

    testWidgets('a name: type @, pick, and the other phone shows an @ until it is read', (tester) async {
      await start0(tester);
      await tapKey(tester, 'group-g');
      await tester.enterText(find.byKey(const Key('message')), 'Hi @bo');
      await tester.pump();
      expect([find.byKey(const Key('name-bob')).evaluate().length, find.byKey(const Key('name-five')).evaluate().length, find.byKey(const Key('name-amy')).evaluate().length], [1, 1, 0]);
      await tapKey(tester, 'name-five');
      expect(box(tester), 'Hi @Bob Five ');
      expect(find.byKey(const Key('name-bob')), findsNothing);
      final id = await write(tester, 'Hi @Bob Five and Gallen');
      expect([hub.store!.message(id)!.mentions.single, api.said.last['mentions']], [(id: 'five', name: 'Bob Five'), ['five']]);
      // An address isn't a name.
      await tester.enterText(find.byKey(const Key('message')), 'mail@bo');
      await tester.pump();
      expect(find.byKey(const Key('name-bob')), findsNothing);
      await back(tester);
      server.put(g, 'n', 'bob', 'text', '@Amy come', salt: '00', data: {'mentions': [{'id': 'amy', 'name': 'Amy'}]});
      await news(tester);
      expect(find.text('@'), findsOneWidget);
      await tapKey(tester, 'group-g');
      await back(tester);
      expect(find.text('@'), findsNothing);
    });

    testWidgets('staff pin one, everybody sees it, and staff take it away', (tester) async {
      await start0(tester, staff: true);
      server.put(g, 'm', 'bob', 'text', 'We meet on Friday', salt: '00');
      await news(tester);
      await tapKey(tester, 'group-g');
      expect(find.byKey(const Key('pinned')), findsNothing);
      await tapKey(tester, 'menu-m');
      await tapKey(tester, 'do-pin');
      expect(find.byKey(const Key('pinned')), findsOneWidget);
      expect(find.text('Gallen pinned a message'), findsOneWidget);
      await tapKey(tester, 'pinned');
      expect(find.textContaining('Bob, '), findsWidgets);
      await tapKey(tester, 'do-unpin');
      expect(find.byKey(const Key('pinned')), findsNothing);
    });

    testWidgets('a member sees the pin and can\'t change it; it all fits on a small phone with large text', (tester) async {
      final handle = tester.ensureSemantics();
      smallPhone(tester);
      await start0(tester);
      server.put(g, 'm', 'gallen', 'text', 'We meet on Friday at nine in the old tea house near the station', salt: '00');
      server.put(g, 'p', 'gallen', 'system', 'Gallen pinned a message', data: {'what': 'pin', 'of': 'm', 'by': 'gallen', 'at': server.now, 'body': 'x', 'salt': '00'});
      g
        ..pin = 'm'
        ..rev += 1;
      await news(tester);
      Future<void> fits(String what) async {
        expect(tester.takeException(), isNull, reason: what);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: what);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: what);
      }

      await tapKey(tester, 'group-g');
      await fits('chat');
      await tapKey(tester, 'pinned');
      expect(find.byKey(const Key('do-unpin')), findsNothing);
      await fits('pinned');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('message')), '@');
      await tester.pump();
      await fits('names');
      final id = await write(tester, 'Mine');
      await tapKey(tester, 'menu-$id');
      await fits('menu');
      await tapKey(tester, 'do-edit');
      await fits('edit');
      handle.dispose();
      await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    });
  });
}

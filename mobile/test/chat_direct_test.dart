import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anchorclub_mobile/src/chat/chat_api.dart';
import 'package:anchorclub_mobile/src/chat/chat_hub.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';
import 'package:anchorclub_mobile/src/chat/chat_sync.dart';
import 'package:anchorclub_mobile/src/chat/chat_words.dart';
import 'package:anchorclub_mobile/src/screens/chat_members_screen.dart';
import 'package:anchorclub_mobile/src/screens/chat_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_screens_test.dart' show FakeAlerts, FakeLock, TestBox;
import 'fake_api.dart';
import 'fake_chat_api.dart';
import 'harness.dart';
import 'layout_test.dart' show smallPhone;
import 'temp_folder.dart';

/// The club chat and one to one (stage 20, docs/chat-direct.md) in the app.
void main() {
  late Directory dir;
  late FakeChatServer server;
  late ChatHub hub;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('direct');
    server = FakeChatServer()
      ..talk = true
      ..now = DateTime.now().millisecondsSinceEpoch
      ..person('gallen', 'Gallen', registered: 'Gallen Tan', staff: true)
      ..person('farah', 'Farah', staff: true)
      ..person('amy', 'Amy', registered: 'Amy Lim')
      ..person('bob', 'Bobby', registered: 'Robert Lee', element: 'wood')
      ..group('g', 'Tea circle', ['gallen', 'amy', 'bob']);
  });
  tearDown(() => deleteFolder(dir));

  Future<void> open(WidgetTester tester, {bool staff = false}) async {
    final auth = FakeAuth(signedIn: true)..member = staff ? 'gallen' : 'amy';
    hub = ChatHub(FakeChatApi(server, auth.member), member: () => auth.memberId, box: TestBox(dir), lock: FakeLock(), phoneAlerts: FakeAlerts());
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

  Future<void> write(WidgetTester tester, String words) async {
    await tester.enterText(find.byKey(const Key('message')), words);
    await tester.pump();
    await tapKey(tester, 'send-message');
  }

  testWidgets('a member writes to the club: told who reads it before it opens; one chat for good', (tester) async {
    await open(tester);
    await tapKey(tester, 'chat-menu');
    await tapKey(tester, 'write-club');
    expect(find.textContaining(clubReads), findsOneWidget);
    await tapKey(tester, 'yes');
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(find.text('The club'), findsOneWidget);
    expect(find.text('All staff read this, tap for info'), findsOneWidget);
    await write(tester, 'When do you open?');
    final club = server.chats.values.singleWhere((g) => g.sort == 'club');
    expect(club.inside, ['amy', 'gallen', 'farah']);
    await tapKey(tester, 'group-info');
    expect(find.text(clubReads), findsOneWidget);
    expect(find.byKey(const Key('group-leave')), findsNothing);
    expect(find.text('Gallen'), findsOneWidget);
    await back(tester);
    await back(tester);
    // Once more from the three dots: the same chat, without a question.
    await tapKey(tester, 'chat-menu');
    await tapKey(tester, 'write-club');
    expect(find.byKey(const Key('yes')), findsNothing);
    expect(find.text('When do you open?'), findsOneWidget);
    await back(tester);
    expect(find.text('The club'), findsOneWidget);
    expect(find.byKey(const Key('bar-members')), findsNothing);
    // Turned off: it can be read, and says why nobody can write.
    server.talk = false;
    await hub.sync!.sync();
    await tester.pumpAndSettle();
    await tapKey(tester, 'group-${club.id}');
    expect(find.byKey(const Key('cant-write')), findsOneWidget);
    expect(find.text('When do you open?'), findsOneWidget);
  });

  testWidgets('staff write to one person, from the list or from a name; nobody runs that chat', (tester) async {
    await open(tester, staff: true);
    await tapKey(tester, 'bar-members');
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byKey(const Key('pick-club')), findsNothing);
    await tapKey(tester, 'pick-amy');
    expect(find.text('Registered name: Amy Lim'), findsOneWidget);
    expect(server.chats.values.where((g) => g.sort == 'direct'), isEmpty, reason: 'nobody is told before the first message');
    await write(tester, 'Your card is ready');
    expect(find.text('One to one, tap for info'), findsOneWidget);
    expect(find.text('Your card is ready'), findsOneWidget);
    await tapKey(tester, 'group-info');
    expect(find.text('Only the two of you read this chat.'), findsOneWidget);
    for (final k in ['group-edit', 'group-add', 'group-close', 'group-picture']) {
      expect(find.byKey(Key(k)), findsNothing, reason: k);
    }
    await tapKey(tester, 'person-amy');
    for (final k in ['do-remove', 'do-owner', 'do-direct']) {
      expect(find.byKey(Key(k)), findsNothing, reason: k);
    }
    await back(tester);
    await back(tester);
    await back(tester);
    // Members again: the chat they have.
    await tapKey(tester, 'pick-amy');
    expect(find.text('Your card is ready'), findsOneWidget);
    await back(tester);
    await back(tester);
    expect(find.text('One to one'), findsOneWidget);
    // From a name in a group: the same chat again.
    await tapKey(tester, 'group-g');
    await tapKey(tester, 'group-info');
    await tapKey(tester, 'person-amy');
    await tapKey(tester, 'do-direct');
    expect(find.text('Your card is ready'), findsOneWidget);
    expect(server.chats.values.where((g) => g.sort == 'direct'), hasLength(1));
  });

  testWidgets('a member sees the members, and writes to one of them; staff aren\'t in that chat', (tester) async {
    server.members = true;
    for (final who in ['bob', 'gallen']) {
      server.answer(who, 'chat_phone_add', {'phone': '$who-phone', 'phone_name': 'P'});
    }
    await open(tester);
    await tapKey(tester, 'bar-members');
    for (final k in ['pick-club', 'pick-bob', 'pick-gallen']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    expect(find.byKey(const Key('pick-amy')), findsNothing, reason: 'not herself');
    await tapKey(tester, 'pick-bob');
    expect(find.text('Registered name: Robert Lee'), findsOneWidget);
    expect(find.text('Only the two of you read this chat.'), findsOneWidget);
    await write(tester, 'Lunch?');
    final g = server.chats.values.singleWhere((g) => g.sort == 'direct');
    expect(g.inside, ['amy', 'bob']);
    expect(g.waiting.values.where((w) => w['body'] == 'Lunch?'), hasLength(1));
    await back(tester);
    await tapKey(tester, 'pick-club');
    await tapKey(tester, 'yes');
    await write(tester, 'When do you open?');
    await back(tester);
    await tapKey(tester, 'pick-gallen');
    await write(tester, 'A question for you');
    await back(tester);
    // From a name in a group: the chat they have.
    await tapKey(tester, 'bar-chat');
    await tapKey(tester, 'group-g');
    await tapKey(tester, 'group-info');
    await tapKey(tester, 'person-bob');
    await tapKey(tester, 'do-direct');
    expect(find.text('Lunch?'), findsOneWidget);
    // Turned off: this chat stops, the one with staff goes on, and the menu has no Members.
    server.members = false;
    await hub.sync!.sync();
    await tester.pumpAndSettle();
    expect(find.text('Writing to another member is turned off right now.'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await back(tester);
    }
    expect(find.byKey(const Key('bar-members')), findsNothing);
    final byStaff = server.chats.values.singleWhere((g) => g.sort == 'direct' && g.inside.contains('gallen'));
    await tapKey(tester, 'group-${byStaff.id}');
    expect(find.byKey(const Key('cant-write')), findsNothing);
    await back(tester);
    // The other way round: the switch for staff and the club off, members go on.
    server
      ..members = true
      ..talk = false;
    await hub.sync!.sync();
    await tester.pumpAndSettle();
    await tapKey(tester, 'group-${byStaff.id}');
    expect(find.byKey(const Key('cant-write')), findsOneWidget);
    await back(tester);
    await tapKey(tester, 'group-${g.id}');
    expect(find.byKey(const Key('cant-write')), findsNothing);
    await back(tester);
    await tapKey(tester, 'bar-members');
    expect([find.byKey(const Key('pick-club')).evaluate().length, find.byKey(const Key('pick-gallen')).evaluate().length, find.byKey(const Key('pick-bob')).evaluate().length], [0, 0, 1]);
  });

  testWidgets('leaving one to one ends it, and says so', (tester) async {
    await open(tester, staff: true);
    await tapKey(tester, 'bar-members');
    await tapKey(tester, 'pick-bob');
    await write(tester, 'Hello');
    await tapKey(tester, 'group-info');
    await tapKey(tester, 'group-leave');
    expect(find.textContaining('nobody can write in it any more'), findsOneWidget);
    await tapKey(tester, 'yes');
    await back(tester);
    expect(find.text('You left this chat. What is on this phone stays.'), findsOneWidget);
  });

  testWidgets('the first message: no connection keeps the words; a second try makes one chat; gone from the page, it still goes out', (tester) async {
    for (final who in ['amy', 'bob']) {
      server.answer(who, 'chat_phone_add', {'phone': '$who-phone', 'phone_name': 'P'});
    }
    await open(tester, staff: true);
    await tapKey(tester, 'bar-members');
    await tapKey(tester, 'pick-bob');
    final api = hub.api as FakeChatApi;
    api.trouble = (when, fn) {
      if (fn == 'chat_direct' && when == 'after') throw const ChatOffline();
    };
    await write(tester, 'Are you coming?');
    expect(find.textContaining('Couldn\'t reach AnchorClub'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Are you coming?'), findsOneWidget);
    api.trouble = null;
    await tester.pump(const Duration(seconds: 5)); // the words that say so go away
    await tapKey(tester, 'send-message');
    expect(find.byType(ChatScreen), findsOneWidget);
    final g = server.chats.values.singleWhere((g) => g.sort == 'direct');
    expect(g.waiting.values.where((w) => w['body'] == 'Are you coming?'), hasLength(1));
    await back(tester);
    await tapKey(tester, 'pick-amy');
    await tester.enterText(find.byKey(const Key('message')), 'On my way out');
    await tester.pump();
    api.slow = Completer();
    await tester.tap(find.byKey(const Key('send-message')));
    await tester.pump();
    await back(tester);
    expect(find.byType(ChatFirstScreen), findsNothing);
    api.slow!.complete();
    api.slow = null;
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    expect(server.chats.values.where((g) => g.sort == 'direct' && g.waiting.values.any((w) => w['body'] == 'On my way out')), hasLength(1));
  });

  testWidgets('Members: somebody who never opened chat, or is blocked, is shown and can\'t be written to; search; no connection', (tester) async {
    server
      ..away.add('bob')
      ..blocks['gallen'] = {'amy'};
    await open(tester, staff: true);
    await tapKey(tester, 'bar-members');
    expect(find.text('Not on chat yet'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);
    await tapKey(tester, 'pick-bob');
    expect(find.textContaining('Bobby isn\'t on chat yet'), findsOneWidget);
    await tapKey(tester, 'pick-amy');
    expect(find.byType(ChatFirstScreen), findsNothing);
    await tester.enterText(find.byKey(const Key('people-words')), 'far');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect([find.byKey(const Key('pick-farah')).evaluate().length, find.byKey(const Key('pick-bob')).evaluate().length], [1, 0]);
    (hub.api as FakeChatApi).offline = true;
    await tapKey(tester, 'bar-chat');
    await tapKey(tester, 'bar-members');
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the chat rules come before the first message, and a pause says why', (tester) async {
    server.rules = {'rev': 1, 'text': 'Be kind.'};
    await open(tester, staff: true);
    await tapKey(tester, 'bar-members');
    await tapKey(tester, 'pick-bob');
    expect(find.byKey(const Key('message')), findsNothing);
    await tapKey(tester, 'rules-first');
    await tapKey(tester, 'rules-yes');
    expect(find.byKey(const Key('message')), findsOneWidget);
    server.paused = true;
    await hub.sync!.sync();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cant-write')), findsOneWidget);
  });

  testWidgets('it all fits on a small phone with large text', (tester) async {
    final handle = tester.ensureSemantics();
    smallPhone(tester);
    await open(tester);
    Future<void> fits(String what) async {
      expect(tester.takeException(), isNull, reason: what);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: what);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: what);
    }

    await fits('list');
    await tapKey(tester, 'chat-menu');
    await tapKey(tester, 'write-club');
    await fits('before');
    await tapKey(tester, 'yes');
    await fits('chat');
    await tapKey(tester, 'group-info');
    await fits('info');
    handle.dispose();
  });

  testWidgets('Members and the first message fit on a small phone with large text', (tester) async {
    final handle = tester.ensureSemantics();
    smallPhone(tester);
    server
      ..person('long', 'Muhammad Hafizuddin bin Abdul', registered: 'Muhammad Hafizuddin bin Abdullah Tan', staff: true)
      ..away.add('bob');
    await open(tester, staff: true);
    await tapKey(tester, 'bar-members');
    for (final (where, go) in [('members', null), ('first message', 'pick-long')]) {
      if (go != null) await tapKey(tester, go);
      expect(tester.takeException(), isNull, reason: where);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: where);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: where);
      await expectLater(tester, meetsGuideline(textContrastGuideline), reason: where);
    }
    handle.dispose();
  });

  test('not on the staff any more: words, files, recordings and the safety copy go, other chats stay', () async {
    server.group('h', 'Garden', ['gallen', 'amy']);
    final folder = Directory('${dir.path}/farah'), key = 'cd' * 32;
    ChatStore openStore() => closeLater(ChatStore.open(folder, key, 'farah'));
    server.join(server.chats['h']!, 'farah');
    final farah = ChatSync(openStore(), FakeChatApi(server, 'farah')), amy = ChatSync(closeLater(ChatStore.open(Directory('${dir.path}/amy2'), key, 'amy')), FakeChatApi(server, 'amy'));
    await farah.sync();
    await amy.sync();
    final club = (await amy.openChat('chat_club', const {})).id!;
    amy.send(club, 'Only for the staff');
    final only = Uint8List.fromList([0xff, 0xd8, 0xff, 1, 2, 3, 0xff, 0xd9]), both = Uint8List.fromList([0xff, 0xd8, 0xff, 4, 5, 6, 0xff, 0xd9]);
    for (final b in [only, both]) {
      amy.store.keepFile(ChatStore.printOf(b), 'image/jpeg', b);
      amy.sendFile(club, {'print': ChatStore.printOf(b), 'type': 'image/jpeg', 'size': b.length});
    }
    amy.sendFile('h', {'print': ChatStore.printOf(both), 'type': 'image/jpeg', 'size': both.length});
    amy.send('h', 'For the garden');
    for (var i = 0; i < 3; i++) {
      await amy.sync();
      await amy.files.idle;
      await farah.sync();
      await farah.files.idle;
    }
    farah.store.copyIfDue();
    farah.store.startDraft(club).file.writeAsBytesSync([1]);
    expect(farah.store.messages(club).where((m) => m.kind != 'system'), hasLength(3));
    expect(farah.store.myFiles, hasLength(2));
    server.notStaff('farah');
    await farah.sync();
    expect([farah.store.group(club), farah.store.messages(club), farah.store.myFiles.single.print, farah.store.draft(club)], [null, isEmpty, ChatStore.printOf(both), null]);
    expect([for (final m in farah.store.messages('h')) m.body], containsAll(['For the garden']));
    expect(Directory('${folder.path}/files').listSync(), hasLength(1));
    await farah.sync();
    expect(farah.store.group(club), isNull);
    // Even when the database is lost right after: the copy and the journal don't have it either.
    farah.dispose();
    farah.store.close();
    File('${folder.path}/chat.db').writeAsBytesSync(List.filled(5000, 7));
    final again = openStore();
    expect([again.rebuilt, again.group(club), again.messages('h').map((m) => m.body)], [1, null, contains('For the garden')]);
    again.close();
    amy
      ..dispose()
      ..store.close();
  });
}

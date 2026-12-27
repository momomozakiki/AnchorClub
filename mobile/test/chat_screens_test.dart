import 'dart:async';
import 'dart:io';

import 'package:anchorclub_mobile/src/bottom_bar.dart';
import 'package:anchorclub_mobile/src/chat/chat_api.dart';
import 'package:anchorclub_mobile/src/chat/chat_box.dart';
import 'package:anchorclub_mobile/src/chat/chat_hub.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';
import 'package:anchorclub_mobile/src/chat/chat_words.dart';
import 'package:anchorclub_mobile/src/chat/phone_alerts.dart';
import 'package:anchorclub_mobile/src/chat/phone_lock.dart';
import 'package:anchorclub_mobile/src/screens/chat_info_screen.dart';
import 'package:anchorclub_mobile/src/screens/chat_list_screen.dart';
import 'package:anchorclub_mobile/src/screens/chat_screen.dart';
import 'package:anchorclub_mobile/src/screens/home_screen.dart';
import 'package:anchorclub_mobile/src/screens/top_up_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_chat_api.dart';
import 'harness.dart';
import 'layout_test.dart' show smallPhone;
import 'login_store_test.dart' show FakeBox;
import 'temp_folder.dart';

/// Answers at once, on the test's own clock: real files can't be waited for inside a widget test.
class TestBox extends ChatBox {
  TestBox(this.dir) : super(keys: FakeBox());
  final Directory dir;
  final key = 'ab' * 32;
  Object? trouble;
  bool lost = false;
  DateTime Function() now = DateTime.now;

  Directory _of(String member) => Directory('${dir.path}/$member');

  @override
  Future<bool> has(String member) async => File('${_of(member).path}/chat.db').existsSync();

  @override
  Future<({ChatStore store, bool lost, ChatStore Function() reopen})> open(String member) async {
    if (trouble != null) throw trouble!;
    ChatStore open() => closeLater(ChatStore.open(_of(member), key, member, now: now));
    return (store: open(), lost: lost, reopen: open);
  }

  @override
  Future<void> remove(String member) async => _of(member).deleteSync(recursive: true);
}

class FakeLock implements PhoneLock {
  bool? has = true;
  bool right = true;
  int asked = 0;

  @override
  Future<bool?> get ready async => has;

  @override
  Future<bool> open(String why) async {
    asked++;
    return right;
  }
}

class FakeAlerts extends PhoneAlerts {
  bool can = true, lets = true;
  String? number = 'fid-1', first;
  int asked = 0, cleared = 0, forgot = 0;
  final tapped = StreamController<String>.broadcast(), numbers = StreamController<String>.broadcast();

  @override
  Future<bool> get possible async => can;
  @override
  Future<bool> get allowed async => lets;
  @override
  Future<bool> ask() async {
    asked++;
    return lets;
  }

  @override
  Future<String?> address() async => number;
  @override
  Stream<String> get newAddress => numbers.stream;
  @override
  Future<void> forget() async => forgot++;
  @override
  Future<String?> get openedWith async {
    final f = first;
    first = null;
    return f;
  }

  @override
  Stream<String> get taps => tapped.stream;
  @override
  Future<void> clear() async => cleared++;
}

void main() {
  late FakeAlerts alerts;
  late Directory dir;
  late FakeChatServer server;
  late FakeChatApi api;
  late TestBox box;
  late FakeLock lock;
  late FakeAuth auth;
  late ChatHub hub;
  late DateTime clock;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('chatui');
    clock = DateTime.now();
    server = FakeChatServer()
      ..now = clock.millisecondsSinceEpoch
      ..person('gallen', 'Gallen', registered: 'Gallen Tan', staff: true)
      ..person('amy', 'Amy', registered: 'Amy Lim')
      ..person('bob', 'Bobby', registered: 'Robert Lee', element: 'wood');
    box = TestBox(dir);
    lock = FakeLock();
    alerts = FakeAlerts();
    auth = FakeAuth(signedIn: true);
  });
  tearDown(() => deleteFolder(dir));

  void say(String by, String words, {String g = 'g', String? id, String? re, int? no}) => server.put(server.chats[g]!, id ?? ChatStore.newId(), by, 'text', words, salt: '00', re: re);

  /// The whole app with chat, on its Chat tab, the notice read.
  Future<void> open(WidgetTester tester, {bool staff = false, bool settings = false, bool notice = true, FakePointsApi? points, List<String> perms = const ['chat.use']}) async {
    auth.member = staff ? 'gallen' : 'amy';
    api = FakeChatApi(server, auth.member);
    hub = ChatHub(api, member: () => auth.memberId, box: box, lock: lock, phoneAlerts: alerts, now: () => clock);
    addTearDown(hub.dispose);
    await start(
        tester,
        points ??
            (FakePointsApi()
              ..isAdmin = staff
              ..permissions = ['points.send', 'news.read', 'offers.use', ...perms, if (staff) ...['chat.open_groups', 'chat.moderate', if (settings) 'chat.settings']]),
        auth: auth,
        chat: hub);
    if (!perms.contains('chat.use')) return;
    await tapKey(tester, 'bar-chat');
    if (notice && hub.sync != null && !hub.understood && !hub.locked) await tapKey(tester, 'chat-understand');
  }

  /// Time for the signal, a round and the drawing.
  Future<void> news(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpAndSettle();
  }

  ChatStore store() => hub.store!;
  final locked = find.text('Your chats are locked.');

  group('where chat is', () {
    testWidgets('with chat: Chat in the bar, Top up as a tile; back goes Home', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('bar-topUp')), findsNothing);
      expect(find.byType(ChatListScreen), findsOneWidget);
      await back(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byKey(const Key('offers')), findsNothing);
      await tapKey(tester, 'top-up');
      expect(find.byType(TopUpForm), findsOneWidget);
      await back(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('without the permission, or with the switch off: everything as before, and no call', (tester) async {
      await open(tester, perms: []);
      expect(find.byKey(const Key('bar-chat')), findsNothing);
      expect(find.byKey(const Key('bar-topUp')), findsOneWidget);
      expect(find.byKey(const Key('offers')), findsOneWidget);
      expect(api.calls, isEmpty);
    });

    testWidgets('a server from before permissions has no chat, also for an admin', (tester) async {
      await open(tester, points: FakePointsApi()..isAdmin = true, perms: []);
      expect(find.byKey(const Key('bar-chat')), findsNothing);
    });

    testWidgets('turned off while the app is open: the bar changes back; on again: the chats are there', (tester) async {
      server.group('g', 'Tea circle', ['gallen', 'amy']);
      final points = FakePointsApi()..permissions = ['chat.use'];
      await open(tester, points: points);
      expect(find.text('Tea circle'), findsOneWidget);
      points.permissions = [];
      await tapKey(tester, 'bar-home');
      await tapKey(tester, 'bar-me');
      await tapKey(tester, 'pin');
      await back(tester);
      expect(find.byKey(const Key('bar-chat')), findsNothing);
      points.permissions = ['chat.use'];
      await tapKey(tester, 'pin');
      await back(tester);
      await tapKey(tester, 'bar-chat');
      expect(find.text('Tea circle'), findsOneWidget);
    });

    testWidgets('no connection at the start: the chats on the phone can be read', (tester) async {
      server.group('g', 'Tea circle', ['gallen', 'amy']);
      final s = ChatStore.open(Directory('${dir.path}/amy'), box.key, 'amy')..setNote('notice', 'read');
      server.answer('amy', 'chat_phone_add', {'phone': s.phoneId, 'phone_name': 'P'});
      say('gallen', 'Saved before');
      s.savePage(server.answer('amy', 'chat_pull', {'phone': s.phoneId, 'have': s.numbers}));
      s.close();
      final points = FakePointsApi()..offline = true;
      api = FakeChatApi(server, 'amy')..offline = true;
      hub = ChatHub(api, member: () => auth.memberId, box: box, lock: lock);
      addTearDown(hub.dispose);
      await start(tester, points, auth: auth, chat: hub);
      await tapKey(tester, 'bar-chat');
      expect(find.text('Gallen: Saved before'), findsOneWidget);
      expect(find.textContaining('No connection.'), findsOneWidget);
      await tapKey(tester, 'group-g');
      expect(find.text('Saved before'), findsOneWidget);
    });
  });

  group('chat\'s own bar', () {
    Finder slot(BarItem i) => find.byKey(Key('bar-${i.name}'));
    BottomBar bar(WidgetTester tester) => tester.widget<BottomBar>(find.byType(BottomBar));

    testWidgets('staff: four places and Home at the right end, raised; Home brings the usual bar back', (tester) async {
      server.group('g', 'Tea circle', ['gallen', 'amy']);
      await open(tester, staff: true);
      expect([for (final i in bar(tester).items) i.label], containsAllInOrder(['Chat', 'Settings', 'Report', 'Home']));
      expect(bar(tester).items.last, BarItem.home);
      expect(slot(BarItem.scan), findsNothing);
      final logo = tester.getCenter(find.byKey(const Key('bar-logo')));
      expect(logo.dx, moreOrLessEquals(tester.getCenter(slot(BarItem.home)).dx, epsilon: 1));
      expect(logo.dx, greaterThan(tester.getCenter(slot(BarItem.report)).dx));
      await tapKey(tester, 'group-g');
      expect(find.byType(BottomBar), findsNothing);
      await back(tester);
      await tester.tapAt(logo - const Offset(0, 24));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(bar(tester).items, BarItem.withChat);
    });

    testWidgets('Members stands there for whoever may write to one person', (tester) async {
      server.talk = true;
      await open(tester, staff: true);
      expect([for (final i in bar(tester).items) i.label], ['Chat', 'Members', 'Settings', 'Report', 'Home']);
    });

    testWidgets('a member has no Report', (tester) async {
      await open(tester);
      expect(bar(tester).items, isNot(contains(BarItem.report)));
    });

    testWidgets('back goes from another tab to the chats, then Home', (tester) async {
      await open(tester, staff: true);
      for (final tab in ['chatSettings', 'report']) {
        await tapKey(tester, 'bar-$tab');
        await back(tester);
        expect(bar(tester).current, BarItem.chat, reason: tab);
      }
      await back(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('the second tap of a double tap on Home doesn\'t open Me', (tester) async {
      await open(tester);
      final at = tester.getCenter(find.byKey(const Key('bar-logo')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at + const Offset(0, 24));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await tapKey(tester, 'bar-me');
      expect(bar(tester).current, BarItem.me);
    });

    testWidgets('chat is turned off, or reports are taken away, while that tab is open', (tester) async {
      final points = FakePointsApi()
        ..isAdmin = true
        ..permissions = ['chat.use', 'chat.moderate'];
      await open(tester, staff: true, points: points);
      await tapKey(tester, 'bar-report');
      server.people['gallen']!['staff'] = false;
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect([bar(tester).current, bar(tester).items.contains(BarItem.report)], [BarItem.chat, false]);
      await tapKey(tester, 'bar-chatSettings');
      points.permissions = [];
      hub.showing.clear();
      Navigator.of(tester.element(find.byType(BottomBar))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await tester.pumpAndSettle();
      await back(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(bar(tester).items, BarItem.plain);
    });

    testWidgets('locked, and before the notice was read: no tab shows anything', (tester) async {
      await open(tester, staff: true, notice: false);
      for (final tab in ['chatSettings', 'report']) {
        await tapKey(tester, 'bar-$tab');
        expect(find.byKey(const Key('chat-understand')), findsOneWidget, reason: tab);
      }
      await tapKey(tester, 'chat-understand');
      hub.locked = true;
      lock.right = false;
      for (final tab in ['chat', 'chatSettings', 'report']) {
        await tapKey(tester, 'bar-$tab');
        expect(locked, findsOneWidget, reason: tab);
      }
    });
  });

  group('the three dots', () {
    Finder item(String key) => find.byKey(Key(key));
    List<String> there() => [for (final k in ['open-group', 'write-club', 'read-all', 'chat-files']) if (item(k).evaluate().isNotEmpty) k];

    testWidgets('each role finds its own things; Read all reads every chat, and tells the server', (tester) async {
      server
        ..talk = true
        ..group('g', 'Tea circle', ['gallen', 'amy'])
        ..group('h', 'Garden', ['gallen', 'amy']);
      await open(tester);
      say('gallen', 'One');
      say('gallen', 'Two', g: 'h');
      await news(tester);
      expect(hub.unread, 2);
      await tapKey(tester, 'chat-menu');
      expect(there(), ['write-club', 'read-all', 'chat-files']);
      await tapKey(tester, 'read-all');
      await news(tester);
      expect(hub.unread, 0);
      expect([for (final g in server.chats.values) g.people['amy']!.read], [server.chats['g']!.last, server.chats['h']!.last]);
      await tapKey(tester, 'chat-menu');
      await tapKey(tester, 'read-all');
      expect(item('read-all'), findsOneWidget, reason: 'nothing to read: it can\'t be tapped');
    });

    testWidgets('staff open groups there, and have no chat with the club', (tester) async {
      server.talk = true;
      await open(tester, staff: true);
      await tapKey(tester, 'chat-menu');
      expect(there(), ['open-group', 'read-all', 'chat-files']);
    });
  });

  group('first time', () {
    testWidgets('the notice comes once, and says more on a second phone', (tester) async {
      server.answer('amy', 'chat_phone_add', {'phone': 'old', 'phone_name': 'Android phone'});
      await open(tester, notice: false);
      expect(find.text(chatNotice), findsOneWidget);
      expect(find.text(chatNever), findsOneWidget);
      expect(find.text(chatSecondPhone), findsOneWidget);
      await tapKey(tester, 'chat-understand');
      expect(find.text('No chats yet'), findsOneWidget);
      await tapKey(tester, 'bar-home');
      await tapKey(tester, 'bar-chat');
      expect(find.text(chatNotice), findsNothing);
    });

    testWidgets('a new phone is told on the old one, and can be logged out', (tester) async {
      await open(tester);
      server.answer('amy', 'chat_phone_add', {'phone': 'other', 'phone_name': 'iPhone'});
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('new-phone')), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('new-phone')), findsNothing);
      await tapKey(tester, 'bar-chatSettings');
      expect(find.text('2 of 2'), findsOneWidget);
      await tapKey(tester, 'phone-out-other');
      await tapKey(tester, 'yes');
      expect(server.phones.keys, [store().phoneId]);
      expect(find.text('1 of 2'), findsOneWidget);
    });

    testWidgets('a third phone says which two there are, and one can go', (tester) async {
      for (final id in ['a', 'b']) {
        server.answer('amy', 'chat_phone_add', {'phone': id, 'phone_name': 'Phone $id'});
      }
      await open(tester);
      expect(find.textContaining('two phones at most'), findsOneWidget);
      await tapKey(tester, 'phone-out-a');
      await tapKey(tester, 'yes');
      expect(find.textContaining('two phones at most'), findsNothing);
      expect(find.text('No chats yet'), findsOneWidget);
    });

    testWidgets('trouble with the phone is said in plain words, with a way to try again', (tester) async {
      box.trouble = const ChatNoKeyStore();
      await open(tester);
      expect(find.textContaining('can\'t keep your chats safely'), findsOneWidget);
      box.trouble = const ChatStoreTooNew();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.textContaining('newer version of the app'), findsOneWidget);
      box.trouble = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text(chatNotice), findsOneWidget);
    });
  });

  group('a group', () {
    setUp(() {
      server
        ..answer('bob', 'chat_phone_add', {'phone': 'bobs', 'phone_name': 'P'}) // so that the server keeps the words
        ..group('g', 'Tea circle', ['gallen', 'amy', 'bob']);
    });

    testWidgets('send, receive, read: the number on the bar, the unread line, and gone after reading', (tester) async {
      await open(tester);
      await tapKey(tester, 'group-g');
      await tester.enterText(find.byKey(const Key('message')), '  Hello  ');
      await tester.pump();
      await tapKey(tester, 'send-message');
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Sent'), findsOneWidget);
      expect(server.chats['g']!.waiting[1]!['body'], 'Hello');
      expect(tester.widget<TextField>(find.byKey(const Key('message'))).controller!.text, '');
      await back(tester);
      say('bob', 'First');
      say('gallen', 'Second');
      await news(tester);
      expect(find.descendant(of: find.byType(BottomBar), matching: find.text('2')), findsOneWidget);
      expect(find.text('Gallen: Second'), findsOneWidget);
      await tapKey(tester, 'group-g');
      final line = tester.getTopLeft(find.byKey(const Key('unread-line'))).dy;
      expect(line, greaterThan(tester.getTopLeft(find.text('Hello')).dy));
      expect(line, lessThan(tester.getTopLeft(find.text('First')).dy));
      expect(server.chats['g']!.people['amy']!.read, 3);
      say('bob', 'While I look');
      await news(tester);
      expect(find.text('While I look'), findsOneWidget);
      expect(find.byKey(const Key('unread-line')), findsOneWidget);
      expect(server.chats['g']!.people['amy']!.read, 4);
      await back(tester);
      expect(hub.unread, 0);
    });

    testWidgets('D15: the display name, and one tap away the registered name, card number and Staff mark', (tester) async {
      await open(tester);
      say('bob', 'I am Bob', id: 'x');
      say('gallen', 'I am staff', id: 'y');
      await news(tester);
      await tapKey(tester, 'group-g');
      expect(find.text('Bobby'), findsOneWidget);
      expect(find.textContaining('Robert'), findsNothing);
      expect(find.text('Staff'), findsOneWidget);
      await tapKey(tester, 'from-x');
      expect(find.text('Registered name: Robert Lee'), findsOneWidget);
      expect(find.text('Earth Card ID No. 00000003'), findsOneWidget);
      expect(find.byKey(const Key('do-remove')), findsNothing);
    });

    testWidgets('somebody who changes their display name is announced in the group', (tester) async {
      await open(tester);
      await tapKey(tester, 'group-g');
      server.people['bob']!['name'] = 'Gallen T';
      server.chats['g']!.rev++;
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect(find.text('Bobby is called Gallen T now'), findsOneWidget);
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect(find.text('Bobby is called Gallen T now'), findsOneWidget);
    });

    testWidgets('reply, copy, delete for me, delete for everyone', (tester) async {
      final copied = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') copied.add((c.arguments as Map)['text']);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await open(tester);
      say('bob', 'Question?', id: 'q');
      await news(tester);
      await tapKey(tester, 'group-g');
      await tapKey(tester, 'menu-q');
      expect(find.byKey(const Key('do-all')), findsNothing, reason: 'only my own');
      await tapKey(tester, 'do-reply');
      expect(find.text('Replying to Bobby'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('message')), 'Answer');
      await tester.pump();
      await tapKey(tester, 'send-message');
      expect(server.chats['g']!.waiting.values.last['re'], 'q');
      expect(find.text('Question?'), findsNWidgets(2), reason: 'the message, and above the answer');
      await tapKey(tester, 'menu-q');
      await tapKey(tester, 'do-copy');
      expect(copied, ['Question?']);
      await tapKey(tester, 'menu-q');
      await tapKey(tester, 'do-me');
      await tapKey(tester, 'yes');
      expect(find.text('Question?'), findsNothing);
      expect(find.text('Earlier message'), findsOneWidget);
      final mine = store().messages('g').last.id;
      await tapKey(tester, 'menu-$mine');
      await tapKey(tester, 'do-all');
      await tapKey(tester, 'yes');
      expect(find.text('Message deleted'), findsOneWidget);
      expect(server.chats['g']!.gone.keys, [mine]);
    });

    testWidgets('who has read it: asked only when I want to know', (tester) async {
      await open(tester);
      await tapKey(tester, 'group-g');
      await tester.enterText(find.byKey(const Key('message')), 'Seen?');
      await tester.pump();
      await tapKey(tester, 'send-message');
      expect(api.calls, isNot(contains('chat_seen')));
      server.chats['g']!.people['bob']!.read = 1;
      await tapKey(tester, 'menu-${store().messages('g').single.id}');
      await tapKey(tester, 'do-seen');
      expect(find.text('Read: 1'), findsOneWidget);
      expect(find.text('Not received yet: 1'), findsOneWidget);
    });

    testWidgets('R12, a refusal and the tunnel: waiting, asked after 24 hours, not sent with the reason', (tester) async {
      box.now = () => clock;
      await open(tester);
      await tapKey(tester, 'group-g');
      api.offline = true;
      await tester.enterText(find.byKey(const Key('message')), 'From the tunnel');
      await tester.pump();
      await tapKey(tester, 'send-message');
      expect(find.text('Waiting'), findsOneWidget);
      final id = store().messages('g').single.id;
      clock = clock.add(const Duration(hours: 25));
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect(find.textContaining('more than 24 hours'), findsOneWidget);
      api.offline = false;
      server.refuse = 'You were sending too fast. Please wait a minute.';
      await tapKey(tester, 'again-$id');
      expect(find.text('Not sent. You were sending too fast. Please wait a minute.'), findsOneWidget);
      expect(find.text('From the tunnel'), findsOneWidget);
      server.refuse = null;
      await tapKey(tester, 'again-$id');
      expect(find.text('Sent'), findsOneWidget);
    });

    testWidgets('what I can\'t do is said instead of a box: only staff, closed, removed', (tester) async {
      await open(tester);
      final g = server.chats['g']!;
      await tapKey(tester, 'group-g');
      Future<void> says(String words) async {
        await hub.sync!.sync();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('message')), findsNothing);
        expect(tester.widget<Text>(find.byKey(const Key('cant-write'))).data, contains(words));
      }

      g
        ..who = 'staff'
        ..rev += 1;
      await says('Only staff can write here');
      g.closed = true;
      await says('closed');
      g.closed = false;
      server.leave(g, 'amy', 'removed');
      await says('not in this group any more');
      server.open = false;
      await back(tester);
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-shut')), findsOneWidget);
    });

    testWidgets('a gap, a kind from a newer app, and what staff removed', (tester) async {
      await open(tester);
      api.offline = true;
      say('bob', 'Lost');
      say('bob', 'Kept', id: 'k');
      server.drop(server.chats['g']!, 1);
      api.offline = false;
      server.put(server.chats['g']!, 'v', 'bob', 'poll', null);
      await news(tester);
      expect(find.text('Bobby: $unknownKind'), findsOneWidget);
      await tapKey(tester, 'group-g');
      expect(find.text(missingWords), findsOneWidget);
      expect(find.text(unknownKind), findsOneWidget);
      server.delete(server.chats['g']!, 'k', 'staff');
      await news(tester);
      expect(find.text('Message removed by staff'), findsOneWidget);
    });

    testWidgets('links can be tapped, only web pages, and the whole address is shown', (tester) async {
      await open(tester);
      say('bob', 'See https://example.com/a and javascript:alert(1)');
      await news(tester);
      await tapKey(tester, 'group-g');
      final links = <String>[];
      tester.allWidgets.whereType<RichText>().forEach((t) => t.text.visitChildren((s) {
            if (s is TextSpan && s.recognizer != null) links.add(s.text!);
            return true;
          }));
      expect(links, ['https://example.com/a']);
    });

    testWidgets('further up nothing jumps: new messages wait below with a number, and aren\'t marked as read', (tester) async {
      await open(tester);
      for (var i = 0; i < 120; i++) {
        say('bob', 'Line $i');
      }
      await news(tester);
      await tapKey(tester, 'group-g');
      expect(find.text('Line 119'), findsOneWidget);
      await tester.fling(find.byKey(const Key('messages')), const Offset(0, 700), 2500);
      await tester.pumpAndSettle();
      final some = find.textContaining('Line ').evaluate().map((e) => (e.widget as Text).data ?? (e.widget as Text).textSpan!.toPlainText()).toList();
      final spot = tester.getTopLeft(find.text(some[3]));
      say('bob', 'New one');
      say('bob', 'New two');
      await news(tester);
      expect(tester.getTopLeft(find.text(some[3])), spot);
      expect(find.descendant(of: find.byKey(const Key('to-end')), matching: find.text('2')), findsOneWidget);
      expect(server.chats['g']!.people['amy']!.read, 120);
      await tapKey(tester, 'to-end');
      expect(find.text('New two'), findsOneWidget);
      expect(server.chats['g']!.people['amy']!.read, 122);
      // All the way up, a page at a time.
      await tester.scrollUntilVisible(find.text('Line 0'), 800, scrollable: find.descendant(of: find.byKey(const Key('messages')), matching: find.byType(Scrollable)));
      expect(find.text('Line 0'), findsOneWidget);
    });

    testWidgets('a half written message is there when I come back', (tester) async {
      await open(tester);
      await tapKey(tester, 'group-g');
      await tester.enterText(find.byKey(const Key('message')), 'Half');
      await back(tester);
      await tapKey(tester, 'group-g');
      expect(find.text('Half'), findsOneWidget);
    });

    testWidgets('too long is refused before it leaves', (tester) async {
      await open(tester);
      await tapKey(tester, 'group-g');
      await tester.enterText(find.byKey(const Key('message')), 'x' * 2001);
      await tester.pump();
      await tapKey(tester, 'send-message');
      expect(find.textContaining('too long'), findsOneWidget);
      expect(store().messages('g'), isEmpty);
    });

    testWidgets('leave and come back', (tester) async {
      await open(tester);
      await tapKey(tester, 'group-g');
      await tapKey(tester, 'group-info');
      expect(find.byKey(const Key('group-add')), findsNothing);
      expect(find.byKey(const Key('group-close')), findsNothing);
      await tapKey(tester, 'group-leave');
      await tapKey(tester, 'yes');
      expect(server.chats['g']!.inside, ['gallen', 'bob']);
      await tapKey(tester, 'group-undo');
      expect(server.chats['g']!.inside, contains('amy'));
      expect(find.byKey(const Key('group-leave')), findsOneWidget);
    });
  });

  group('staff', () {
    testWidgets('F1: open a group with people by name and by element; a lost answer opens no second one', (tester) async {
      for (var i = 0; i < 3; i++) {
        server.person('w$i', 'Wood $i', element: 'wood');
      }
      await open(tester, staff: true);
      await tapKey(tester, 'chat-menu');
      await tapKey(tester, 'open-group');
      await tapKey(tester, 'group-save');
      expect(find.textContaining('Give the group a name'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('group-name')), 'Hill walk');
      await tapKey(tester, 'colour-2');
      await tester.enterText(find.byKey(const Key('people-words')), 'amy');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pick-bob')), findsNothing);
      await tapKey(tester, 'pick-amy');
      await tapKey(tester, 'element-wood');
      expect(find.textContaining('5 chosen'), findsOneWidget);
      await tapKey(tester, 'pick-w1');
      expect(find.textContaining('4 chosen'), findsOneWidget);
      var lost = false;
      api.trouble = (when, fn) {
        if (fn == 'chat_open' && when == 'after' && !lost) {
          lost = true;
          throw const ChatOffline();
        }
      };
      await tapKey(tester, 'group-save');
      expect(find.textContaining('Couldn\'t reach AnchorClub'), findsOneWidget);
      await tapKey(tester, 'group-save');
      final g = server.chats.values.single;
      expect([g.name, g.colour, g.who, g.inside.toSet()], ['Hill walk', 2, 'all', {'gallen', 'amy', 'bob', 'w0', 'w2'}]);
      expect(find.text('Hill walk'), findsOneWidget);
    });

    testWidgets('change, add, remove, hand over, close and open again', (tester) async {
      server
        ..person('sue', 'Sue', staff: true)
        ..group('g', 'Tea circle', ['gallen', 'amy', 'sue']);
      final g = server.chats['g']!;
      await open(tester, staff: true);
      await tapKey(tester, 'group-g');
      await tapKey(tester, 'group-info');
      await tapKey(tester, 'group-edit');
      await tester.enterText(find.byKey(const Key('group-name')), 'Coffee circle');
      await tester.tap(find.text('Staff only'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'group-save');
      expect([g.name, g.who], ['Coffee circle', 'staff']);
      expect(find.byType(ChatInfoScreen), findsOneWidget);
      await tapKey(tester, 'group-add');
      expect(find.byKey(const Key('pick-amy')), findsNothing, reason: 'is in it already');
      await tapKey(tester, 'pick-bob');
      await tapKey(tester, 'people-add');
      expect(g.inside, contains('bob'));
      await tapKey(tester, 'person-amy');
      expect(find.byKey(const Key('do-owner')), findsNothing, reason: 'not staff');
      await tapKey(tester, 'do-remove');
      await tapKey(tester, 'yes');
      expect(g.inside, isNot(contains('amy')));
      await tapKey(tester, 'person-sue');
      await tapKey(tester, 'do-owner');
      expect(g.owner, 'sue');
      await tapKey(tester, 'group-close');
      await tapKey(tester, 'yes');
      expect(g.closed, isTrue);
      expect(find.byKey(const Key('group-add')), findsNothing);
      await tapKey(tester, 'group-reopen');
      expect(g.closed, isFalse);
    });

    testWidgets('50 people at most, and the element button says when there are more', (tester) async {
      for (var i = 0; i < 60; i++) {
        server.person('f$i', 'Fire ${'$i'.padLeft(2, '0')}', element: 'fire');
      }
      await open(tester, staff: true);
      await tapKey(tester, 'chat-menu');
      await tapKey(tester, 'open-group');
      await tapKey(tester, 'element-fire');
      expect(find.textContaining('49 chosen'), findsOneWidget);
      expect(find.textContaining('there are more'), findsOneWidget);
    });
  });

  group('care and control', () {
    setUp(() {
      server
        ..answer('bob', 'chat_phone_add', {'phone': 'bobs', 'phone_name': 'P'})
        ..group('g', 'Tea circle', ['gallen', 'amy', 'bob']);
    });

    testWidgets('the rules come before the first message, and a waiting message goes out after the yes', (tester) async {
      server.rules = {'rev': 3, 'text': 'Be kind to everybody.'};
      await open(tester);
      expect(find.byKey(const Key('chat-rules')), findsOneWidget);
      hub.sync!.send('g', 'Written on another screen');
      await news(tester);
      expect(store().messages('g').last.state, 'waiting');
      await tapKey(tester, 'group-g');
      expect(find.byKey(const Key('message')), findsNothing);
      await tapKey(tester, 'rules-first');
      expect(find.text('Be kind to everybody.'), findsOneWidget);
      await tapKey(tester, 'rules-yes');
      expect(find.byKey(const Key('message')), findsOneWidget);
      expect(server.chats['g']!.waiting.values.last['body'], 'Written on another screen');
      await back(tester);
      expect(find.byKey(const Key('chat-rules')), findsNothing);
    });

    testWidgets('a pause and a stop: said on the list and in the chat, also without a connection, and nothing is lost', (tester) async {
      await open(tester);
      await tapKey(tester, 'group-g');
      server.paused = true;
      await tester.enterText(find.byKey(const Key('message')), 'In the pause');
      await tester.pump();
      await tapKey(tester, 'send-message');
      expect(tester.widget<Text>(find.byKey(const Key('cant-write'))).data, 'Chat is paused by the club.');
      expect(find.text('Waiting'), findsOneWidget);
      api.offline = true;
      await back(tester);
      expect(find.byKey(const Key('chat-halt')), findsOneWidget);
      api.offline = false;
      server
        ..paused = false
        ..stops['amy'] = 'Rude';
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect(find.textContaining('stopped you'), findsOneWidget);
      expect(find.textContaining('Rude'), findsNothing);
      server.stops.clear();
      await hub.sync!.sync();
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect(store().messages('g').last.state, 'sent');
    });

    testWidgets('F6: a member reports; the message and what is around it goes along', (tester) async {
      await open(tester);
      for (var i = 0; i < 8; i++) {
        say('bob', 'Line $i', id: 'm$i');
      }
      await news(tester);
      await tapKey(tester, 'group-g');
      await tapKey(tester, 'menu-m6');
      expect(find.byKey(const Key('do-staff')), findsNothing);
      await tapKey(tester, 'do-report');
      expect(find.textContaining('This message and 6 around it go to the staff.'), findsOneWidget);
      await tapKey(tester, 'report-send');
      expect(find.text('Pick a reason.'), findsOneWidget);
      await tapKey(tester, 'reason-rude');
      await tapKey(tester, 'report-send');
      final r = server.reports.single;
      expect([r['reason'], r['message'], (r['items'] as List).map((i) => (i as Map)['body']).toList()], ['rude', 'm6', ['Line 1', 'Line 2', 'Line 3', 'Line 4', 'Line 5', 'Line 6', 'Line 7']]);
      expect(find.byType(ChatScreen), findsOneWidget);
      // Deleted for everyone meanwhile: it can still be reported for 7 days.
      server.delete(server.chats['g']!, 'm5', 'sender');
      await news(tester);
      await tapKey(tester, 'menu-m5');
      await tapKey(tester, 'do-report');
      expect(find.text('Line 5'), findsOneWidget);
    });

    testWidgets('a report about staff says that it goes to a Super Admin only', (tester) async {
      await open(tester);
      say('gallen', 'Hm', id: 's');
      await news(tester);
      await tapKey(tester, 'group-g');
      await tapKey(tester, 'menu-s');
      await tapKey(tester, 'do-report');
      expect(find.textContaining('a Super Admin only'), findsOneWidget);
    });

    testWidgets('block somebody: their words, their number and their last line are gone, and come back', (tester) async {
      await open(tester);
      say('bob', 'Nasty', id: 'n');
      await news(tester);
      await tapKey(tester, 'group-g');
      await tapKey(tester, 'from-n');
      await tapKey(tester, 'do-block');
      await tapKey(tester, 'yes');
      expect(find.text('Nasty'), findsNothing);
      expect(find.text(blockedWords), findsOneWidget);
      await back(tester);
      say('bob', 'More');
      await news(tester);
      expect(hub.unread, 0);
      expect(find.text('Bobby: $blockedWords'), findsOneWidget);
      await tapKey(tester, 'bar-chatSettings');
      await tapKey(tester, 'unblock-bob');
      await back(tester);
      expect(find.text('Bobby: More'), findsOneWidget);
    });

    testWidgets('staff can\'t be blocked, and a member has no staff buttons', (tester) async {
      await open(tester);
      say('gallen', 'Hello', id: 's');
      await news(tester);
      expect(find.byKey(const Key('bar-report')), findsNothing);
      await tapKey(tester, 'group-g');
      await tapKey(tester, 'from-s');
      expect(find.byKey(const Key('do-block')), findsNothing);
      expect(find.byKey(const Key('do-stop')), findsNothing);
      await back(tester);
      await back(tester);
      await tapKey(tester, 'bar-chatSettings');
      expect(find.byKey(const Key('chat-pause')), findsNothing);
    });

    testWidgets('staff handle a report: words, who reported, remove, stop, close', (tester) async {
      await open(tester, staff: true, settings: true);
      server.contact = 'Ask Gallen';
      say('bob', 'Before', id: 'b');
      say('bob', 'Rude words', id: 'r');
      server.answer('amy', 'chat_report', {'id': 'rep', 'chat': 'g', 'message': 'r', 'reason': 'rude', 'note': 'Please look', 'items': [
        {'id': 'b', 'body': 'Changed', 'salt': 'xx'},
        {'id': 'r', 'body': 'Rude words', 'salt': '00'},
      ]});
      await hub.sync!.sync();
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('bar-report')), matching: find.text('1')), findsOneWidget);
      await tapKey(tester, 'bar-report');
      await tapKey(tester, 'report-rep');
      expect(find.text('"Please look"'), findsOneWidget);
      expect(find.textContaining('registered as Robert Lee'), findsOneWidget);
      expect(find.text('NOT the words that were sent.'), findsOneWidget);
      expect(find.text('These are the words that were sent.'), findsOneWidget);
      expect(find.textContaining('Amy'), findsNothing);
      await tapKey(tester, 'report-name');
      await tapKey(tester, 'yes');
      expect(find.textContaining('Reported by Amy Lim'), findsOneWidget);
      await tapKey(tester, 'report-remove');
      await tapKey(tester, 'yes');
      expect(server.chats['g']!.gone['r']!.by, 'staff');
      expect(find.byKey(const Key('report-remove')), findsNothing);
      await tapKey(tester, 'report-stop');
      await tester.enterText(find.byKey(const Key('stop-reason')), 'Rude');
      await tapKey(tester, 'stop-yes');
      expect(server.stops, {'bob': 'Rude'});
      expect(find.textContaining('until staff lift it'), findsOneWidget);
      await tapKey(tester, 'report-close');
      await tester.enterText(find.byKey(const Key('close-words')), 'Removed it');
      await tapKey(tester, 'close-yes');
      expect(find.text('No open reports.'), findsOneWidget);
      await back(tester);
      await tapKey(tester, 'bar-chatSettings');
      expect(find.text('Ask Gallen'), findsOneWidget);
      await tapKey(tester, 'chat-pause');
      await tapKey(tester, 'yes');
      expect(server.paused, isTrue);
      await tapKey(tester, 'chat-pause');
      expect(server.paused, isFalse);
    });

    testWidgets('staff remove a message in their group, and stop its writer', (tester) async {
      await open(tester, staff: true);
      say('bob', 'Spam', id: 'x');
      await news(tester);
      await tapKey(tester, 'group-g');
      await tapKey(tester, 'menu-x');
      await tapKey(tester, 'do-staff');
      await tapKey(tester, 'yes');
      expect(find.text('Message removed by staff'), findsOneWidget);
      await tapKey(tester, 'from-x');
      await tapKey(tester, 'do-stop');
      await tester.enterText(find.byKey(const Key('stop-reason')), 'Spam');
      await tapKey(tester, 'stop-yes');
      expect(server.stops.keys, ['bob']);
    });
  });

  group('the lock', () {
    Future<void> away(WidgetTester tester, Duration time) async {
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      clock = clock.add(time);
      for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
    }

    testWidgets('off at first; on: asks after a minute away, also over an open chat; off again needs the lock too', (tester) async {
      server.group('g', 'Tea circle', ['gallen', 'amy']);
      await open(tester);
      await away(tester, const Duration(hours: 1));
      expect([locked.evaluate().length, lock.asked], [0, 0]);
      lock.has = false;
      await tapKey(tester, 'bar-chatSettings');
      await tapKey(tester, 'chat-lock');
      expect(find.textContaining('Set a screen lock'), findsOneWidget);
      expect(hub.lockOn, isFalse);
      lock.has = true;
      await tapKey(tester, 'chat-lock');
      expect(hub.lockOn, isTrue);
      await back(tester);
      await tapKey(tester, 'group-g');
      await away(tester, const Duration(seconds: 30));
      expect(locked, findsNothing);
      lock.right = false;
      say('gallen', 'Not for others');
      await away(tester, const Duration(minutes: 2));
      expect(locked, findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Not for others'), findsNothing);
      expect(server.chats['g']!.people['amy']!.read, 0, reason: 'nobody has seen it');
      lock.right = true;
      await tapKey(tester, 'chat-unlock');
      expect(find.text('Not for others'), findsOneWidget);
      await tester.pumpAndSettle();
      await back(tester);
      await tapKey(tester, 'bar-chatSettings');
      lock.right = false;
      await tapKey(tester, 'chat-lock');
      expect(hub.lockOn, isTrue);
    });

    testWidgets('a new start of the app is locked; a phone that has no lock any more doesn\'t shut the chats for ever; an error does not open them', (tester) async {
      ChatStore.open(Directory('${dir.path}/amy'), box.key, 'amy')
        ..setNote('notice', 'read')
        ..setNote('lock', 'on')
        ..close();
      lock
        ..right = false
        ..has = null;
      await open(tester);
      expect(locked, findsOneWidget);
      lock.has = false;
      await tapKey(tester, 'chat-unlock');
      expect(locked, findsNothing);
    });
  });

  group('log out', () {
    setUp(() => server.group('g', 'Tea circle', ['gallen', 'amy']));

    testWidgets('F13 keep: the chats stay for this account only', (tester) async {
      await open(tester);
      await tapKey(tester, 'bar-home');
      await tapKey(tester, 'bar-me');
      await tapKey(tester, 'log-out');
      expect(find.textContaining('only copy of your chats'), findsOneWidget);
      await tapKey(tester, 'do-keep');
      expect([auth.signedIn, hub.sync, File('${dir.path}/amy/chat.db').existsSync(), server.phones.length], [false, null, true, 1]);
    });

    testWidgets('F13 remove: asks once more, then nothing is left, here or waiting on the server', (tester) async {
      await open(tester);
      await tapKey(tester, 'bar-home');
      await tapKey(tester, 'bar-me');
      await tapKey(tester, 'log-out');
      await tapKey(tester, 'do-remove');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(auth.signedIn, isTrue);
      await tapKey(tester, 'log-out');
      await tapKey(tester, 'do-remove');
      await tapKey(tester, 'yes');
      expect([auth.signedIn, Directory('${dir.path}/amy').existsSync(), server.phones], [false, false, isEmpty]);
    });

    testWidgets('everywhere: the others end first, so without a connection nothing changes', (tester) async {
      await open(tester);
      await tapKey(tester, 'bar-home');
      await tapKey(tester, 'bar-me');
      auth.offline = true;
      await tapKey(tester, 'log-out-all');
      await tapKey(tester, 'yes');
      expect(auth.signedIn, isTrue);
      expect(find.textContaining('Couldn\'t reach AnchorClub'), findsOneWidget);
      auth.offline = false;
      await tapKey(tester, 'log-out-all');
      await tapKey(tester, 'yes');
      expect([auth.signedIn, auth.everywhere], [false, 1]);
    });
  });

  group('alerts', () {
    setUp(() => server
      ..alertsOn = true
      ..group('g', 'Tea circle', ['gallen', 'amy', 'bob']));

    testWidgets('offered once there is a group; the phone asks only after "Turn on"', (tester) async {
      await open(tester);
      expect(alerts.asked, 0);
      await tapKey(tester, 'alerts-yes');
      expect(alerts.asked, 1);
      expect(server.addresses, {store().phoneId: 'fid-1'});
      expect(find.byKey(const Key('alerts-offer')), findsNothing);
      alerts.numbers.add('fid-2');
      await news(tester);
      expect(server.addresses.values, ['fid-2'], reason: 'Google gave the app another number');
      await tapKey(tester, 'bar-chatSettings');
      await tapKey(tester, 'chat-alerts');
      expect([server.addresses, alerts.forgot, hub.alerts.on], [isEmpty, 1, false]);
    });

    testWidgets('"Not now" is remembered, and the switch stays in the settings', (tester) async {
      await open(tester);
      await tapKey(tester, 'alerts-no');
      expect(find.byKey(const Key('alerts-offer')), findsNothing);
      expect([alerts.asked, server.addresses], [0, isEmpty]);
      await tapKey(tester, 'bar-chatSettings');
      await tapKey(tester, 'chat-alerts');
      expect(server.addresses, hasLength(1));
    });

    testWidgets('not offered: no sender at the club yet, an app without Firebase, no group', (tester) async {
      server.alertsOn = false;
      await open(tester);
      expect(find.byKey(const Key('alerts-offer')), findsNothing);
      await tapKey(tester, 'bar-chatSettings');
      expect(find.byKey(const Key('chat-alerts')), findsNothing);
    });

    testWidgets('an app without Firebase never asks the server', (tester) async {
      alerts.can = false;
      await open(tester);
      expect(find.byKey(const Key('alerts-offer')), findsNothing);
      expect(api.calls, isNot(contains('chat_alert_set')));
    });

    testWidgets('the phone says no, or Google can\'t be reached: said in plain words, and nothing is saved', (tester) async {
      alerts.lets = false;
      await open(tester);
      await tapKey(tester, 'alerts-yes');
      expect(find.textContaining('doesn\'t let AnchorClub show notifications'), findsOneWidget);
      alerts
        ..lets = true
        ..number = null;
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await tapKey(tester, 'alerts-yes');
      expect(find.textContaining('can\'t be turned on right now'), findsOneWidget);
      expect([server.addresses, hub.alerts.undecided], [isEmpty, true]);
    });

    testWidgets('turned on, then taken away in the phone\'s settings: the switch says so, and it works again by itself', (tester) async {
      await open(tester);
      await tapKey(tester, 'alerts-yes');
      hub.stop();
      alerts.lets = false;
      await hub.start();
      await news(tester);
      expect(server.addresses, isEmpty);
      await tapKey(tester, 'bar-chatSettings');
      expect(find.text(alertsBlocked), findsOneWidget);
      alerts.lets = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      final before = alerts.cleared;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await news(tester);
      expect(alerts.cleared, before + 1, reason: 'the member is here: nothing needs to show any more');
      expect(find.text(alertsAbout), findsOneWidget);
      expect(server.addresses, hasLength(1));
    });

    testWidgets('a tap opens the chat, also when the app was closed, and on top of what is there', (tester) async {
      alerts.first = 'g';
      await open(tester, notice: false);
      await tapKey(tester, 'chat-understand');
      expect(tester.widget<ChatScreen>(find.byType(ChatScreen)).chat, 'g', reason: 'after the notice');
      alerts.tapped.add('g');
      await news(tester);
      expect(find.byType(ChatScreen, skipOffstage: false), findsOneWidget, reason: 'it is open already');
      await back(tester);
      await tapKey(tester, 'bar-home');
      await tapKey(tester, 'top-up');
      alerts.tapped.add('g');
      await news(tester);
      expect(find.byType(ChatScreen), findsOneWidget);
      await back(tester);
      expect(find.byType(TopUpForm), findsOneWidget);
    });

    testWidgets('a tap for a new group waits until the group is here; for one that isn\'t mine nothing opens', (tester) async {
      await open(tester);
      alerts.tapped.add('new');
      await news(tester);
      expect(find.byType(ChatScreen), findsNothing);
      server.group('new', 'New circle', ['gallen', 'amy']);
      await hub.sync!.sync();
      await news(tester);
      expect(tester.widget<ChatScreen>(find.byType(ChatScreen)).chat, 'new');
    });

    testWidgets('locked chats: a tap opens the lock first', (tester) async {
      await open(tester);
      store().setNote('lock', 'on');
      lock.right = false;
      hub.stop();
      await hub.start();
      await news(tester);
      alerts.tapped.add('g');
      await news(tester);
      expect(locked, findsOneWidget);
      lock.right = true;
      await tapKey(tester, 'chat-unlock');
      expect(tester.widget<ChatScreen>(find.byType(ChatScreen)).chat, 'g');
    });

    testWidgets('at log out Google forgets this phone\'s number; the next member decides for themselves', (tester) async {
      await open(tester);
      await tapKey(tester, 'alerts-yes');
      hub.stop();
      expect(alerts.forgot, 1);
      auth.member = 'bob';
      api = FakeChatApi(server, 'bob');
      final next = ChatHub(api, member: () => 'bob', box: box, lock: lock, phoneAlerts: alerts);
      addTearDown(next.dispose);
      await next.start();
      await next.sync!.sync();
      await tester.pump(const Duration(milliseconds: 10));
      expect([next.alerts.on, next.alerts.undecided], [false, true]);
    });
  });

  testWidgets('every chat screen fits on a small phone with large text, with names for screen readers', (tester) async {
    smallPhone(tester);
    final handle = tester.ensureSemantics();
    server
      ..person('long', 'Muhammad Hafizuddin bin Abdul', registered: 'Muhammad Hafizuddin bin Abdullah Tan', staff: true)
      ..group('g', 'A rather long name for a chat group here', ['gallen', 'amy', 'long']);
    await open(tester, staff: true);
    say('long', 'A long message without an end. ' * 12, id: 'l1');
    say('gallen', 'Waaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaay https://example.com/${'long' * 20}', re: 'l1');
    await news(tester);
    Future<void> fits(String where) async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: where);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: where);
      await expectLater(tester, meetsGuideline(textContrastGuideline), reason: where);
    }

    await fits('list');
    await tapKey(tester, 'chat-menu');
    await fits('three dots');
    await tapKey(tester, 'open-group');
    await fits('open a group');
    await back(tester);
    await tapKey(tester, 'bar-chatSettings');
    await fits('settings');
    await back(tester);
    await tapKey(tester, 'group-g');
    await tester.enterText(find.byKey(const Key('message')), 'Mine');
    await tester.pump();
    await tapKey(tester, 'send-message');
    await fits('chat');
    await tester.scrollUntilVisible(find.byKey(const Key('menu-l1')), 100,
        scrollable: find.descendant(of: find.byKey(const Key('messages')), matching: find.byType(Scrollable)));
    await tester.longPress(find.textContaining('A long message without').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('do-copy')), findsOneWidget);
    await fits('menu');
    await back(tester);
    await tapKey(tester, 'group-info');
    await fits('info');
    await tapKey(tester, 'person-long');
    await fits('person');
    await back(tester);
    await back(tester);
    await Scrollable.ensureVisible(tester.element(find.textContaining('A long message without').first), alignment: .5);
    await tester.pumpAndSettle();
    await tester.longPress(find.textContaining('A long message without').first);
    await tester.pumpAndSettle();
    await tapKey(tester, 'do-report');
    await fits('report');
    await tapKey(tester, 'reason-spam');
    await tester.enterText(find.byKey(const Key('report-note')), 'A long note. ' * 15);
    await tapKey(tester, 'report-send');
    await back(tester);
    await tapKey(tester, 'bar-report');
    await fits('reports');
    await tapKey(tester, 'report-${server.reports.single['id']}');
    await fits('one report');
    await tapKey(tester, 'report-stop');
    await fits('stop');
    handle.dispose();
  });

  testWidgets('speed: a group with 10,000 messages opens at once, and 100 waiting messages come in under a second', (tester) async {
    server.group('g', 'Tea circle', ['gallen', 'amy']);
    for (var i = 0; i < 10000; i++) {
      say('gallen', 'Message number $i with a few more words in it');
    }
    server.pageSize = 500;
    await open(tester);
    await hub.sync!.sync();
    await tester.pumpAndSettle();
    final watch = Stopwatch()..start();
    await tester.tap(find.byKey(const Key('group-g')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final opened = watch.elapsedMilliseconds;
    expect(find.byType(ChatScreen), findsOneWidget);
    await tester.pumpAndSettle();
    server.pageSize = 100;
    for (var i = 0; i < 100; i++) {
      server.put(server.chats['g']!, ChatStore.newId(), 'gallen', 'text', 'Waiting $i', salt: '00');
    }
    watch.reset();
    await hub.sync!.sync();
    await tester.pump();
    final came = watch.elapsedMilliseconds;
    // ignore: avoid_print
    print('Opened in $opened ms, 100 messages in $came ms (on this computer, not a phone)');
    expect([opened < 300, came < 1000], [true, true], reason: '$opened, $came');
    await tester.pumpAndSettle();
  });
}

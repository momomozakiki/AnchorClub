import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anchorclub_mobile/src/chat/chat_hub.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';
import 'package:anchorclub_mobile/src/chat/chat_sync.dart';
import 'package:anchorclub_mobile/src/chat/file_make.dart';
import 'package:anchorclub_mobile/src/chat/phone_files.dart';
import 'package:anchorclub_mobile/src/screens/chat_file_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'chat_screens_test.dart' show FakeAlerts, FakeLock, TestBox;
import 'fake_api.dart';
import 'fake_chat_api.dart';
import 'harness.dart';
import 'layout_test.dart' show smallPhone;
import 'temp_folder.dart';

/// The phone's own pickers and other apps, as a stand-in. Making a photo ready is tested in chat_files_test.dart.
class FakePhoneFiles extends PhoneFiles {
  PickedFile? next;
  String? trouble, cantShow;
  final asked = <String>[], shown = <String>[], shared = <String>[];

  Future<PickedFile?> _give(String what) async {
    asked.add(what);
    if (trouble != null) throw FileTrouble(trouble!);
    return next;
  }

  @override
  Future<PickedFile?> photo({required bool camera}) => _give(camera ? 'camera' : 'photo');
  @override
  Future<PickedFile?> document() => _give('document');
  @override
  Future<ReadyFile> readyToSend(PickedFile f, {required bool photo}) async => photo
      ? (bytes: f.bytes, details: <String, dynamic>{'type': 'image/jpeg', 'size': f.bytes.length, 'print': ChatStore.printOf(f.bytes), 'w': 40, 'h': 30, 'preview': 'QUJD'})
      : readyDocument(f.bytes, f.name);
  @override
  Future<Uint8List> readyPicture(Uint8List photo) async => photo;
  @override
  Future<String?> show(File file, String type) async {
    shown.add(file.path);
    return cantShow;
  }

  @override
  Future<void> share(File file, String type, String name) async => shared.add(name);
}

void main() {
  late Directory dir;
  late FakeChatServer server;
  late FakePhoneFiles files;
  late ChatHub hub;
  late ChatSync bob;
  final photo = img.encodeJpg(img.Image(width: 40, height: 30)..clear(img.ColorRgb8(200, 80, 20)));
  final pdf = Uint8List.fromList('%PDF-1.7 rules of the club'.codeUnits);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('fileui');
    server = FakeChatServer()
      ..now = DateTime.now().millisecondsSinceEpoch
      ..person('gallen', 'Gallen', registered: 'Gallen Tan', staff: true)
      ..person('amy', 'Amy', registered: 'Amy Lim')
      ..person('bob', 'Bobby', registered: 'Robert Lee', element: 'wood')
      ..group('g', 'Tea circle', ['gallen', 'amy', 'bob'])
      ..group('h', 'Garden', ['gallen', 'amy', 'bob']);
    files = FakePhoneFiles();
  });
  tearDown(() => deleteFolder(dir));

  /// Files move on the real clock, and what waits for them goes on at the next pump.
  Future<void> real(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
      await tester.pump(const Duration(milliseconds: 8));
    }
  }

  Future<void> move(WidgetTester tester, [ChatSync? s]) async {
    for (var i = 0; i < 3; i++) {
      unawaited((s ?? hub.sync!).sync());
      await real(tester);
    }
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {bool staff = false}) async {
    final auth = FakeAuth(signedIn: true)..member = staff ? 'gallen' : 'amy';
    hub = ChatHub(FakeChatApi(server, auth.member), member: () => auth.memberId, box: TestBox(dir), lock: FakeLock(), phoneAlerts: FakeAlerts(), phoneFiles: files);
    addTearDown(hub.dispose);
    bob = ChatSync(closeLater(ChatStore.open(Directory('${dir.path}/bob'), 'cd' * 32, 'bob')), FakeChatApi(server, 'bob'));
    addTearDown(() {
      bob.dispose();
      bob.store.close();
    });
    await move(tester, bob);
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

  String from(String chat, Uint8List b, {String type = 'image/jpeg', String body = '', String? name}) {
    bob.store.keepFile(ChatStore.printOf(b), type, b);
    return bob.sendFile(chat, {'type': type, 'size': b.length, 'print': ChatStore.printOf(b), 'w': 40, 'h': 30, 'preview': 'QUJD', 'name': ?name}, body: body);
  }

  Future<String> gets(WidgetTester tester, Uint8List b, {String chat = 'g', String type = 'image/jpeg', String body = '', String? name}) async {
    final id = from(chat, b, type: type, body: body, name: name);
    await move(tester, bob);
    await move(tester);
    return id;
  }

  /// The line at the bottom goes away by itself.
  Future<void> gone(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  Finder label(String s) => find.bySemanticsLabel(RegExp(RegExp.escape(s)));

  testWidgets('a photo with words: picked, shown once more, sent; one of the same again is one file', (tester) async {
    await open(tester);
    await tapKey(tester, 'group-g');
    await tester.enterText(find.byKey(const Key('message')), 'Look at this');
    await tapKey(tester, 'attach');
    await tapKey(tester, 'do-photo');
    expect(find.byType(ChatSendFileScreen), findsNothing); // changed their mind
    files.next = (bytes: photo, name: 'IMG_1.jpg');
    await tapKey(tester, 'attach');
    await tapKey(tester, 'do-camera');
    expect(find.text('Send to Tea circle'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('caption'))).controller!.text, 'Look at this');
    await tester.tap(find.byKey(const Key('file-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Waiting').evaluate().length + find.text('Sending').evaluate().length, 1);
    await move(tester);
    expect(find.text('Sent'), findsOneWidget);
    expect([find.text('Look at this').evaluate().length, tester.widget<TextField>(find.byKey(const Key('message'))).controller!.text], [1, '']);
    expect(label('Photo. Open'), findsOneWidget);
    await tapKey(tester, 'attach');
    await tapKey(tester, 'do-photo');
    await tester.tap(find.byKey(const Key('file-send'))); // a wheel turns until it is up
    await real(tester);
    await move(tester);
    expect(hub.store!.myFiles.single.uses, hasLength(2));
    expect(files.asked, ['photo', 'camera', 'photo']);
    await tester.tap(find.byKey(Key('file-${hub.store!.messages('g').last.id}')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPhotoScreen), findsOneWidget);
    await tapKey(tester, 'photo-share');
    expect(files.shared, ['AnchorClub photo.jpg']);
    await back(tester);
    await back(tester);
    expect(find.text('You: Photo'), findsOneWidget);
  });

  testWidgets('a document: name, kind and size; it opens in the phone\'s own app; what chat doesn\'t take is said', (tester) async {
    await open(tester);
    await tapKey(tester, 'group-g');
    files.next = (bytes: Uint8List.fromList([0x4d, 0x5a, 0, 1]), name: 'game.exe');
    await tapKey(tester, 'attach');
    await tapKey(tester, 'do-document');
    expect(find.textContaining('This kind of file can\'t be sent.'), findsOneWidget);
    await gone(tester);
    files.trouble = 'The camera can\'t be opened.';
    await tapKey(tester, 'attach');
    await tapKey(tester, 'do-camera');
    expect(find.text('The camera can\'t be opened.'), findsOneWidget);
    await gone(tester);
    files
      ..trouble = null
      ..next = (bytes: pdf, name: 'Club rules.pdf');
    await tapKey(tester, 'attach');
    await tapKey(tester, 'do-document');
    expect(find.text('Club rules.pdf'), findsOneWidget);
    await tester.tap(find.byKey(const Key('file-send'))); // a wheel turns until it is up
    await real(tester);
    await move(tester);
    final id = hub.store!.messages('g').last.id;
    expect(label('Club rules.pdf, PDF, 1 KB. Open'), findsOneWidget);
    await tapKey(tester, 'file-$id');
    expect(files.shown.single, endsWith('.pdf'));
    files.cantShow = 'This phone has no app for PDF files.';
    await tapKey(tester, 'file-$id');
    expect(find.text('This phone has no app for PDF files.'), findsOneWidget);
    await move(tester, bob);
    expect(bob.store.file(id)!.here, isTrue);
  });

  testWidgets('received, sent on, erased, asked for again, and in My files', (tester) async {
    await open(tester);
    final id = await gets(tester, photo, body: 'From Bob');
    expect(find.text('Bobby: Photo: From Bob'), findsOneWidget);
    await tapKey(tester, 'group-g');
    await tapKey(tester, 'menu-$id');
    expect(find.byKey(const Key('do-file')), findsNothing);
    await tapKey(tester, 'do-on');
    await tester.tap(find.byKey(const Key('to-h')));
    await real(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Sent on to Garden.'), findsOneWidget);
    await move(tester);
    expect(hub.store!.myFiles.single.uses, hasLength(2));
    await back(tester);
    await tapKey(tester, 'bar-chatSettings');
    await tapKey(tester, 'chat-files');
    expect(find.textContaining('1 file, 1 KB.'), findsOneWidget);
    expect(find.textContaining(RegExp('In (Garden, Tea circle|Tea circle, Garden)')), findsOneWidget);
    final print = ChatStore.printOf(photo);
    await tapKey(tester, 'mine-$print');
    expect(find.byType(ChatPictureScreen), findsOneWidget);
    await back(tester);
    await tapKey(tester, 'mine-menu-$print');
    await tapKey(tester, 'do-erase');
    await tapKey(tester, 'yes');
    expect(find.textContaining('No photos, documents or voice messages yet.'), findsOneWidget);
    await back(tester);
    await back(tester);
    await tapKey(tester, 'group-g');
    expect(find.text('Not on this phone. Tap to ask for it again.'), findsOneWidget);
    await tester.tap(find.byKey(Key('file-$id')));
    await real(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Asked for.'), findsOneWidget);
    await move(tester, bob);
    await move(tester);
    expect(hub.store!.file(id)!.here, isTrue);
    expect(find.textContaining('Asked for.'), findsNothing);
  });

  testWidgets('staff remove a file everywhere: the message stays, the file goes', (tester) async {
    await open(tester, staff: true);
    final id = await gets(tester, photo, body: 'From Bob');
    await tapKey(tester, 'group-g');
    await tapKey(tester, 'menu-$id');
    await tapKey(tester, 'do-file');
    await tapKey(tester, 'remove-yes');
    expect(find.textContaining('Give a reason'), findsOneWidget);
    await tapKey(tester, 'menu-$id');
    await tapKey(tester, 'do-file');
    await tester.enterText(find.byKey(const Key('remove-reason')), 'Not suitable');
    await tapKey(tester, 'remove-yes');
    await move(tester);
    expect(find.text('Removed by the club.'), findsOneWidget);
    expect(find.text('From Bob'), findsOneWidget);
    expect(server.files.removed.single.never, isTrue);
    await move(tester, bob);
    expect(bob.store.myFiles, isEmpty);
    await tapKey(tester, 'menu-$id');
    expect(find.byKey(const Key('do-file')), findsNothing);
    expect(find.byKey(const Key('do-on')), findsNothing);
  });

  testWidgets('a report takes the file along; staff look at it', (tester) async {
    await open(tester);
    final id = await gets(tester, photo);
    await tapKey(tester, 'group-g');
    await tapKey(tester, 'menu-$id');
    await tapKey(tester, 'do-report');
    expect(find.textContaining('The file goes along.'), findsOneWidget);
    await tapKey(tester, 'reason-unsuitable');
    await tester.tap(find.byKey(const Key('report-send')));
    await real(tester);
    await tester.pumpAndSettle();
    final report = server.reports.single['id'] as String;
    expect(server.files.reported[report]!.key, isNotNull);
    final seen = await tester.runAsync(() async => ChatSync(bob.store, FakeChatApi(server, 'gallen')).files.reported(report));
    expect(seen!.bytes, photo);
  });

  testWidgets('a group gets a picture, and somebody who is added gets it too, without a line', (tester) async {
    server.person('sue', 'Sue');
    await open(tester, staff: true);
    await tapKey(tester, 'group-g');
    await tapKey(tester, 'group-info');
    files.next = (bytes: photo, name: 'x.jpg');
    await tapKey(tester, 'group-picture');
    expect(find.text('Change the picture'), findsOneWidget);
    expect(hub.store!.group('g')!.picture, photo);
    await tapKey(tester, 'group-add');
    await tapKey(tester, 'pick-sue');
    await tapKey(tester, 'people-add');
    expect([for (final m in hub.store!.messages('g')) m.body].where((b) => '$b'.contains('picture')), hasLength(1));
    final sue = ChatSync(closeLater(ChatStore.open(Directory('${dir.path}/sue'), 'ef' * 32, 'sue')), FakeChatApi(server, 'sue'));
    await move(tester, sue);
    expect(sue.store.group('g'), isNotNull);
    sue
      ..dispose()
      ..store.close();
  });

  testWidgets('the switch off: no button to send, what is here can still be opened', (tester) async {
    await open(tester);
    final id = await gets(tester, photo);
    server.files.on = false;
    await move(tester);
    await tapKey(tester, 'group-g');
    expect(find.byKey(const Key('attach')), findsNothing);
    await tapKey(tester, 'menu-$id');
    expect(find.byKey(const Key('do-on')), findsNothing);
    expect(find.byKey(const Key('do-share')), findsOneWidget);
    await back(tester);
    await tapKey(tester, 'file-$id');
    expect(find.byType(ChatPhotoScreen), findsOneWidget);
  });

  testWidgets('the file screens fit on a small phone with large text, with names for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    smallPhone(tester);
    await open(tester, staff: true);
    Future<void> fits(String what) async {
      expect(tester.takeException(), isNull, reason: what);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: what);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: what);
    }

    const long = 'The rules of the club for the year 2027 and what changed since the last ones.pdf';
    final doc = await gets(tester, pdf, type: 'application/pdf', name: long);
    final pic = await gets(tester, photo, body: 'Words under it');
    await tapKey(tester, 'group-g');
    await fits('bubbles');
    hub.store!.fileState(ChatStore.printOf(photo), 'missing');
    hub.store!.fileState(ChatStore.printOf(pdf), 'asked');
    hub.sync!.changed();
    await tester.pumpAndSettle();
    await fits('not here');
    hub.store!.fileState(ChatStore.printOf(photo), 'here');
    hub.store!.fileState(ChatStore.printOf(pdf), 'here');
    hub.sync!.changed();
    await tester.pumpAndSettle();
    await tapKey(tester, 'menu-$pic');
    await fits('menu');
    await tapKey(tester, 'do-on');
    await fits('send on');
    await back(tester);
    await tapKey(tester, 'file-$pic');
    await fits('photo');
    await back(tester);
    files.next = (bytes: pdf, name: long);
    await tapKey(tester, 'attach');
    await fits('what to send');
    await tapKey(tester, 'do-document');
    await fits('before sending');
    await back(tester);
    await tapKey(tester, 'menu-$doc');
    await tapKey(tester, 'do-file');
    await fits('remove');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await back(tester);
    await tapKey(tester, 'bar-chatSettings');
    await tapKey(tester, 'chat-files');
    await fits('my files');
    handle.dispose();
  });
}

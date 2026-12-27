import 'dart:io';
import 'dart:ui' as ui;

import 'package:anchorclub_mobile/src/chat/chat_hub.dart';
import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/element.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/theme.dart';
import 'package:anchorclub_mobile/src/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/chat_screens_test.dart' show FakeAlerts, FakeLock, TestBox;
import '../test/fake_api.dart';
import '../test/fake_chat_api.dart';
import '../test/fake_club_api.dart';
import '../test/harness.dart';

/// Makes the pictures for the store pages from the app itself, with made-up members (docs/google-play/5-store-page.md):
///   flutter test tool/store_pictures_test.dart
/// They land in docs/google-play/pictures. Not part of "flutter test".
void main() {
  const out = '../docs/google-play/pictures';
  final shot = GlobalKey();
  late Directory dir;

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    WidgetsApp.debugAllowBannerOverride = false;
    final folder = Directory('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
    Future<void> load(String family, List<String> files) async {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(File('${folder.path}/$f').readAsBytes().then((b) => ByteData.view(b.buffer)));
      }
      await l.load();
    }

    await load('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']);
    await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
    // For the three Chinese signs on the card. Any font of this computer that has them.
    final chinese = ['/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc', '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc'].map(File.new).where((f) => f.existsSync()).firstOrNull;
    if (chinese != null) await (FontLoader('Noto Sans SC')..addFont(chinese.readAsBytes().then((b) => ByteData.view(b.buffer)))).load();
  });
  setUp(() => dir = Directory.systemTemp.createTempSync('store'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> save(WidgetTester tester, String name, double ratio) async {
    // Pictures load on the real clock.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final image = await (shot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: ratio);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('the phone pictures', (tester) async {
    debugDisableShadows = false;
    tester.view
      ..physicalSize = const Size(1080, 1920)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final server = FakeChatServer()
      ..talk = true
      ..more = true
      ..person('gallen', 'Wei Ling', staff: true)
      ..person('amy', 'Amira')
      ..person('bob', 'Daniel', element: 'wood')
      ..person('mei', 'Mei Hua', element: 'water');
    final g = server.group('g', 'Weekend hikers', ['gallen', 'amy', 'bob', 'mei']);
    server.group('h', 'Tea circle', ['gallen', 'amy', 'mei'], colour: 2);
    final auth = FakeAuth(signedIn: true);
    final hub = ChatHub(FakeChatApi(server, 'amy'), member: () => auth.memberId, box: TestBox(dir), lock: FakeLock(), phoneAlerts: FakeAlerts());
    addTearDown(hub.dispose);
    LedgerEntry row(int days, int amount, int after, String kind, String who, String? note) => LedgerEntry(
      createdAt: now.subtract(Duration(days: days, hours: 2)),
      amount: amount,
      balanceAfter: after,
      kind: kind,
      counterparty: who,
      note: note,
    );
    final points = FakePointsApi()
      ..balance = 2450
      ..permissions = ['points.send', 'news.read', 'offers.use', 'chat.use', 'companies.use', 'rewards.use']
      ..rows = [
        row(1, -150, 2450, 'transfer_out', 'Daniel (Earth Card ID No. 00000012)', 'Lunch'),
        row(3, 600, 2600, 'admin_issue', 'AnchorClub', 'Came to a club event'),
        row(6, 200, 2000, 'transfer_in', 'Mei Hua (Earth Card ID No. 00000019)', 'Tickets'),
      ];
    final club = FakeClubApi()
      ..element = ClubElement.water
      ..posts = [
        NewsPost(
          title: 'Beach clean-up on Saturday',
          body: 'We meet at 8 in the morning at the east gate. Bring a hat and water. Everybody who helps gets 100 points.',
          pinned: true,
          createdAt: now.subtract(const Duration(days: 1)),
        ),
        NewsPost(
          title: 'New partner: Kopi Corner',
          body: 'Show your Earth Card and get a free slice of cake with every coffee until the end of the month.',
          createdAt: now.subtract(const Duration(days: 4)),
        ),
      ];
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: app(points, club: club, auth: auth, chat: hub),
      ),
    );
    await tester.pumpAndSettle();
    await save(tester, '1-home', 2.625);
    await tapKey(tester, 'bar-chat');
    await tapKey(tester, 'chat-understand');
    var at = now.subtract(const Duration(minutes: 42)).millisecondsSinceEpoch;
    void say(String by, String words, {String? id, String? re, String chat = 'g'}) {
      server
        ..now = at += 180000
        ..put(server.chats[chat]!, id ?? 'm$at', by, 'text', words, salt: '00', re: re);
    }

    say('mei', 'The new oolong is lovely', chat: 'h');
    say('gallen', 'Sunday, 7:30 at the north entrance. Bring water and good shoes.', id: 'pin');
    say('bob', 'I am in! Is the path dry again?');
    say('mei', 'Yes, I walked it yesterday.', re: 'm$at');
    say('amy', 'I will bring fruit for everybody.');
    say('bob', 'Perfect, see you on Sunday!');
    server.put(g, 'p', 'gallen', 'system', null, data: {'what': 'pin', 'of': 'pin', 'by': 'gallen', 'at': at, 'body': 'x', 'salt': '00'});
    g
      ..pin = 'pin'
      ..rev += 1;
    await hub.sync!.sync();
    await tester.pumpAndSettle();
    await save(tester, '3-chats', 2.625);
    await tapKey(tester, 'group-g');
    await save(tester, '2-chat', 2.625);
    await back(tester);
    await tapKey(tester, 'bar-home'); // chat has its own menu; Home brings the normal one back
    await tapKey(tester, 'bar-me');
    await tapKey(tester, 'history');
    await save(tester, '4-points', 2.625);
    await back(tester);
    await tapKey(tester, 'me-news');
    await save(tester, '5-news', 2.625);
    debugDisableShadows = true;
  });

  testWidgets('the banner', (tester) async {
    tester.view
      ..physicalSize = const Size(1024, 500)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: Scaffold(
            body: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.skyTop, AppColors.blue]),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 72),
                  const AppLogo(size: 210),
                  const SizedBox(width: 48),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'AnchorClub',
                          style: TextStyle(fontSize: 78, fontWeight: FontWeight.w900, color: Colors.white),
                        ),
                        SizedBox(height: 10),
                        Text(
                          'Your card, your points\nand your club in one app',
                          style: TextStyle(fontSize: 34, height: 1.3, fontWeight: FontWeight.w500, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await save(tester, 'banner', 1);
  });
}

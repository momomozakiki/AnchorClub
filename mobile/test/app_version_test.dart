import 'dart:io';

import 'package:anchorclub_mobile/src/app_version.dart';
import 'package:anchorclub_mobile/src/screens/update_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'harness.dart';

void main() {
  test('the version in the code is the one of the build', () {
    // By lines: Git on Windows may write the file with \r\n.
    expect(File('pubspec.yaml').readAsLinesSync(), contains('version: $appVersion+$appBuild'));
    expect(File('CHANGELOG.md').readAsStringSync(), contains('## [$appVersion+$appBuild]'));
  });

  test('what the server says about the newest app', () {
    final newer = {'ok': true, 'version': '0.14.0', 'build': 15, 'newer': true, 'too_old': false, 'notes': 'Photos', 'site': 'https://club.example/'};
    final a = AppNews.parse(newer);
    expect([a.version, a.notes, a.tooOld, '${a.page('privacy')}'], ['0.14.0', 'Photos', false, 'https://club.example/#privacy']);
    final same = AppNews.parse({...newer, 'newer': false, 'too_old': true, 'site': null});
    expect([same.version, same.notes, same.tooOld, same.site], [null, null, false, const AppNews().site]);
    for (final site in ['http://club.example/', 'https://club.example', 'https://club@evil.example/', 'javascript:alert(1)/', 7]) {
      expect(AppNews.parse({...newer, 'site': site}).site, const AppNews().site, reason: '$site');
    }
    for (final odd in [null, 'x', <String, Object>{}, {'ok': false}, {'ok': true}]) {
      expect(AppNews.parse(odd).version, isNull);
    }
  });

  testWidgets('nothing about updates while this is the newest; the version is in Me', (tester) async {
    await start(tester, FakePointsApi());
    expect(find.byKey(const Key('new-app')), findsNothing);
    await tester.tap(find.text('Me'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('log-out')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text(appVersion), findsOneWidget);
    expect(find.text('Privacy notice'), findsOneWidget);
  });

  testWidgets('a newer app: a card on Home that says to keep this one until then', (tester) async {
    await start(tester, FakePointsApi(), club: FakeClubApi()..news026 = const AppNews(version: '0.14.0'));
    expect(find.textContaining('There is a newer app, version 0.14.0. Install it over this app.'), findsOneWidget);
  });

  testWidgets('too old: asked at the start, and never locked out', (tester) async {
    await start(tester, FakePointsApi(), club: FakeClubApi()..news026 = const AppNews(version: '0.14.0', notes: 'Photos', tooOld: true));
    expect(find.text('Please update the app'), findsOneWidget);
    expect(find.text('Photos'), findsOneWidget);
    await tapKey(tester, 'update-later');
    expect(find.byKey(const Key('send')), findsOneWidget);
  });

  testWidgets('the button opens the page of the website', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(MaterialApp(
        home: UpdateScreen(news: const AppNews(version: '0.14.0', site: 'https://club.example/'), onLater: () {}, open: (u) async => (opened..add(u)).isNotEmpty)));
    await tester.tap(find.byKey(const Key('update')));
    expect(opened, [Uri.parse('https://club.example/#app')]);
  });
}

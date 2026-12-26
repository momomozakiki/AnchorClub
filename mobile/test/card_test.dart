import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:anchorclub_mobile/src/cards/card_designs.dart';
import 'package:anchorclub_mobile/src/cards/member_card.dart';
import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/element.dart';
import 'package:anchorclub_mobile/src/theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'harness.dart';

const longName = 'Muhammad Hafizuddin bin Abdull';
const stock = 'Super Admin: your top-ups create new points.';

Widget card(String design,
        {double width = 328, double scale = 1, String name = 'Alice', String? status, ClubElement element = ClubElement.earth}) =>
    MaterialApp(
      theme: buildTheme(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: RepaintBoundary(
                key: const Key('shot'),
                child: MemberCard(
                    name: name,
                    memberNo: 7,
                    element: element,
                    design: design,
                    balance: 123456789,
                    onToggleHidden: () {},
                    status: status),
              ),
            ),
          ),
        ),
      ),
    );

/// The font of an Android phone, from the Flutter that runs the test: the test font is far too wide
/// to say which part of the picture is behind a word.
Future<void> _loadRoboto() async {
  final fonts = Directory('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
  final loader = FontLoader('Roboto');
  // Flutter spells the names Roboto-Regular.ttf. Only Windows and macOS find them in small letters.
  final files = {for (final f in fonts.listSync().whereType<File>()) f.uri.pathSegments.last.toLowerCase(): f};
  for (final style in ['regular', 'medium', 'bold', 'black']) {
    final file = files['roboto-$style.ttf']!;
    loader.addFont(file.readAsBytes().then((b) => ByteData.sublistView(b)));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadRoboto);

  test('unknown designs and my_element without an element fall back to the usual one', () {
    expect(cardDesigns.map((d) => d.id), ['deep_sky', 'open_sky', 'my_element', 'clean_white', 'earth_night']);
    for (final id in [null, '', 'gold_plated', 'my_element']) {
      expect(cardDesignOf(id, null).id, 'deep_sky', reason: '$id');
    }
    expect(cardDesignOf('my_element', ClubElement.fire).id, 'my_element');
    expect(cardDesignsFor(null).map((d) => d.id), isNot(contains('my_element')));
  });

  for (final d in cardDesigns) {
    testWidgets('${d.id}: everything fits, with the name and ID at the bottom left', (tester) async {
      for (final (width, scale, name, status) in [
        (328.0, 1.0, 'Alice', null),
        (328.0, 1.0, longName, stock),
        (328.0, 1.3, longName, stock),
        (328.0, 1.3, '陈美玲', stock),
        (380.0, 1.0, 'A very long registered name that needs more than two whole lines on the card', null),
      ]) {
        await tester.pumpWidget(card(d.id, width: width, scale: scale, name: name, status: status));
        final box = tester.getRect(find.byType(MemberCard));
        final nameBox = tester.getRect(find.byKey(const Key('card-name')));
        final id = tester.getRect(find.byKey(const Key('card-id')));
        expect(box.bottom - id.bottom, moreOrLessEquals(id.left - box.left, epsilon: .5));
        expect(nameBox.left, id.left);
        expect(nameBox.bottom, lessThanOrEqualTo(id.top));
        expect(box.height, greaterThanOrEqualTo(width * 54 / 85.6 - .5));
        if (status != null) {
          expect(tester.getRect(find.byKey(const Key('card-status'))).bottom, lessThan(nameBox.top));
        }
      }
    });

    testWidgets('${d.id}: every word reaches 4.5 to 1 against what is behind it', (tester) async {
      for (final element in d.needsElement ? ClubElement.values : [ClubElement.earth]) {
        for (final scale in [1.0, 1.3]) {
          await tester.pumpWidget(card(d.id, scale: scale, name: longName, status: stock, element: element));
          final worst = await tester.runAsync(() => _worstContrast(tester));
          for (final MapEntry(key: text, value: ratio) in worst!.entries) {
            expect(ratio, greaterThanOrEqualTo(4.5), reason: '${element.name} x$scale "$text"');
          }
        }
      }
    });
  }

  group('choosing', () {
    String shownDesign(WidgetTester tester) => cardDesignOf(tester.widget<MemberCard>(find.byType(MemberCard)).design, ClubElement.earth).id;

    Future<void> openDesigns(WidgetTester tester, FakeClubApi club, {FakePointsApi? api}) async {
      tester.view.physicalSize = const Size(400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await start(tester, api ?? FakePointsApi(), club: club);
      expect(shownDesign(tester), 'deep_sky');
      await tapKey(tester, 'bar-me');
      await tapKey(tester, 'card-design');
    }

    testWidgets('saves once, shows it is busy, and Home has the new card', (tester) async {
      final club = FakeClubApi()..gate = Completer();
      await openDesigns(tester, club);
      expect(find.byType(MemberCard), findsNWidgets(5));
      expect(find.textContaining('points'), findsNothing, reason: 'no balance here');
      await tester.tap(find.byKey(const Key('design-earth_night')));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byKey(const Key('design-open_sky')));
      await tester.pump();
      club.gate!.complete();
      await tester.pumpAndSettle();
      expect(club.calls.where((c) => c.startsWith('setCardDesign')), ['setCardDesign:earth_night']);
      expect(find.text('Your card is now "Earth at night".'), findsOneWidget);
      expect(find.text('In use'), findsOneWidget);
      await back(tester);
      expect(find.text('Earth at night'), findsOneWidget);
      await tapKey(tester, 'bar-home');
      expect(shownDesign(tester), 'earth_night');
    });

    testWidgets('a failure puts the old card back and says why', (tester) async {
      final club = FakeClubApi()..step016Missing = true;
      await openDesigns(tester, club);
      await tapKey(tester, 'design-clean_white');
      expect(find.text(cardDesignsOff), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('design-deep_sky')), matching: find.text('In use')), findsOneWidget);
      await back(tester);
      await tapKey(tester, 'bar-home');
      expect(shownDesign(tester), 'deep_sky');
    });

    testWidgets('My element is left out for a Super Admin', (tester) async {
      await openDesigns(tester, FakeClubApi(), api: FakePointsApi()..isAdmin = true..isSuperAdmin = true);
      expect(find.byType(MemberCard), findsNWidgets(4));
      expect(find.byKey(const Key('design-my_element')), findsNothing);
    });
  });
}

/// For each text on the card, its lowest contrast with any pixel behind it. The words themselves are
/// made see-through first, which repaints the card without moving anything.
Future<Map<String, double>> _worstContrast(WidgetTester tester) async {
  final shot = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
  final origin = shot.localToGlobal(Offset.zero);
  final places = <(String, Rect, Color)>[];
  for (final p in tester.renderObjectList<RenderParagraph>(
      find.descendant(of: find.byType(MemberCard), matching: find.byType(RichText)))) {
    final span = p.text as TextSpan;
    final label = span.toPlainText();
    if (label.runes.every((r) => r >= 0xe000 && r <= 0x10ffff)) continue; // the eye icon
    final color = span.style!.color!;
    final to = p.getTransformTo(shot);
    places.add((label, MatrixUtils.transformRect(to, Offset.zero & p.size), color));
    p.text = _clear(span);
  }
  expect(places.length, greaterThanOrEqualTo(6), reason: 'found the texts at $origin');
  tester.binding.scheduleFrame();
  await tester.pump();
  final image = await shot.toImage();
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  double light(Color c) => c.computeLuminance();
  final result = <String, double>{};
  for (final (label, rect, color) in places) {
    var worst = 21.0;
    for (var y = rect.top.ceil(); y < rect.bottom.floor() && y < image.height; y++) {
      for (var x = rect.left.ceil(); x < rect.right.floor() && x < image.width; x++) {
        final i = (y * image.width + x) * 4;
        final back = light(Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2)));
        final front = light(color);
        final (a, b) = front > back ? (front, back) : (back, front);
        final ratio = (a + .05) / (b + .05);
        if (ratio < worst) worst = ratio;
      }
    }
    result[label] = worst;
  }
  image.dispose();
  return result;
}

TextSpan _clear(TextSpan s) => TextSpan(
      text: s.text,
      style: (s.style ?? const TextStyle()).copyWith(color: const Color(0x00000000)),
      children: [for (final c in s.children ?? const <InlineSpan>[]) _clear(c as TextSpan)],
      semanticsLabel: s.semanticsLabel,
      locale: s.locale,
    );

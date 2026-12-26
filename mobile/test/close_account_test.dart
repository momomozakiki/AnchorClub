import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'harness.dart';
import 'layout_test.dart' show smallPhone;

/// "Delete my account" under Me (database step 032).
void main() {
  late FakeClubApi club;
  setUp(() => club = FakeClubApi());

  Future<void> open(WidgetTester tester) async {
    await start(tester, FakePointsApi(), club: club);
    await tapKey(tester, 'bar-me');
    await tapKey(tester, 'close-account');
  }

  testWidgets('ask, see when, and take it back', (tester) async {
    club.closing = (on: true, asked: null, from: null, points: 1250, staff: false);
    await open(tester);
    expect(find.text('You still have 1,250 points.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('close-note')), 'Moving away');
    await tapKey(tester, 'close-ask');
    expect(club.calls, isNot(contains('askAccountClosing')));
    expect(find.text('You have 7 days to change your mind.'), findsOneWidget);
    await tapKey(tester, 'yes');
    expect([club.closingNote, find.byKey(const Key('close-asked')).evaluate().length, find.byKey(const Key('close-ask')).evaluate().length], ['Moving away', 1, 0]);
    await tapKey(tester, 'close-stop');
    expect([club.closing.asked, find.byKey(const Key('close-ask')).evaluate().length], [null, 1]);
  });

  testWidgets('no connection: it says so, and what was typed stays', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const Key('close-note')), 'Bye');
    club.failure = 'No connection.';
    await tapKey(tester, 'close-ask');
    await tapKey(tester, 'yes');
    expect([find.byKey(const Key('close-problem')).evaluate().length, find.text('Bye').evaluate().length], [1, 1]);
  });

  testWidgets('staff, turned off, and a server without the step: each says what to do', (tester) async {
    club.closing = (on: true, asked: null, from: null, points: 0, staff: true);
    await open(tester);
    expect(find.byKey(const Key('close-staff')), findsOneWidget);
    await back(tester);
    club.closing = (on: false, asked: null, from: null, points: 0, staff: false);
    await tapKey(tester, 'close-account');
    expect([find.byKey(const Key('close-site')).evaluate().length, find.byKey(const Key('close-ask')).evaluate().length], [1, 0]);
    await back(tester);
    club.failure = 'This isn\'t ready yet.';
    await tapKey(tester, 'close-account');
    expect(find.byKey(const Key('close-site')), findsOneWidget);
  });

  testWidgets('fits on a small phone with large text', (tester) async {
    smallPhone(tester);
    club.closing = (on: true, asked: null, from: null, points: 1250, staff: false);
    await open(tester);
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'close-ask');
    await tapKey(tester, 'yes');
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  test('what the server says', () {
    final a = closingFrom({'ok': true, 'on': true, 'asked': '2026-12-26T10:00:00+00:00', 'from': '2027-01-02T10:00:00+00:00', 'points': 5, 'staff': false});
    expect([a.on, a.asked!.toUtc().day, a.from!.toUtc().day, a.points, a.staff], [true, 26, 2, 5, false]);
    expect(() => closingFrom({'ok': false, 'message': 'Please log in again.'}), throwsA(isA<ClubError>()));
    expect(() => closingFrom(null), throwsA(isA<ClubError>()));
  });
}

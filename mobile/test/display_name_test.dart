import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/display_name.dart';
import 'package:anchorclub_mobile/src/element.dart';
import 'package:anchorclub_mobile/src/screens/confirm_screen.dart';
import 'package:anchorclub_mobile/src/screens/display_name_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'harness.dart';

const code = 'ACPT1.abcdefghijklmnopqrstuvwxyz012345';

void main() {
  String cardName(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('card-name'))).data!;

  Future<void> openName(WidgetTester tester, FakeClubApi club, {FakePointsApi? api}) async {
    await start(tester, api ?? FakePointsApi(), club: club);
    await tapKey(tester, 'bar-me');
    await tapKey(tester, 'change-name');
  }

  test('rules match the server', () {
    expect(cleanDisplayName('  Ali \u3000 Baba\u00a0'), 'Ali Baba');
    expect(cleanDisplayName('   '), '');
    expect(displayNameLength('😀😀'), 2, reason: 'code points, not UTF-16 units');
    for (final ok in ['', '  ', 'A', '陈美玲', 'a' * 30, ' ${'a' * 30} ', '😀' * 30]) {
      expect(displayNameProblem(ok), isNull, reason: ok);
    }
    for (final bad in [
      'a' * 31, '😀' * 31, 'Ali\u202eBaba', 'Ali\u200bBaba', '👨\u200d👩', 'Ali\tBaba', //
      'Earth Card 00000001', 'EARTHCARD', 'earth  card',
    ]) {
      expect(displayNameProblem(bad), isNotNull, reason: bad);
    }
  });

  test('a profile without the new columns has no display name or design', () {
    MyProfile of(ClubElement? element, {String? name, String? design, bool reset = false}) =>
        (element: element, displayName: name, cardDesign: design, mustChangePassword: reset, twoStep: null);
    expect(profileFromRow({'membership_type': 'wood'}), of(ClubElement.wood));
    expect(profileFromRow({'membership_type': 'air', 'display_name': 'Ace', 'card_design': 'open_sky'}),
        of(null, name: 'Ace', design: 'open_sky'));
    expect(profileFromRow({'must_change_password': true}), of(null, reset: true));
    expect(profileFromRow(null), of(null));
  });
  test('the answers of the two save functions', () {
    expect(savedValue({'ok': true, 'display_name': 'Ace'}, 'display_name'), 'Ace');
    expect(savedValue({'ok': true, 'display_name': null}, 'display_name'), isNull);
    expect(() => savedValue({'ok': false, 'error': 'too_long', 'message': 'Too long.'}, 'display_name'),
        throwsA(isA<ClubError>().having((e) => e.message, 'message', 'Too long.')));
    expect(() => savedValue(null, 'display_name'), throwsA(isA<ClubError>()));
    for (final missing in ['PGRST202', '42883']) {
      expect(clubMessage(missing, notReady: displayNamesOff), 'Display names aren\'t switched on yet. Please try again later.');
      expect(clubMessage(missing, notReady: cardDesignsOff), 'Card designs aren\'t switched on yet. Please try again later.');
    }
  });

  testWidgets('typed name shows on the preview, and once saved on the card and in Me', (tester) async {
    final club = FakeClubApi();
    await openName(tester, club);
    expect(cardName(tester), 'Alice');
    expect(find.text('0 / 30'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('display-name')), ' Ace   of Clubs ');
    await tester.pump();
    expect(cardName(tester), 'Ace of Clubs');
    expect(find.text('12 / 30'), findsOneWidget);
    await tapKey(tester, 'save-name');
    expect(club.calls, contains('setDisplayName:Ace of Clubs'));
    expect(find.byType(DisplayNameScreen), findsNothing);
    expect(find.text('Ace of Clubs'), findsNWidgets(2), reason: 'the heading and the row in Me');
    await tapKey(tester, 'bar-home');
    expect(cardName(tester), 'Ace of Clubs');
  });

  testWidgets('empty goes back to the registered name', (tester) async {
    final club = FakeClubApi()..displayName = 'Ace';
    await openName(tester, club);
    expect(cardName(tester), 'Ace');
    await tester.enterText(find.byKey(const Key('display-name')), '');
    await tester.pump();
    expect(cardName(tester), 'Alice');
    await tapKey(tester, 'save-name');
    expect(club.displayName, isNull);
    await tapKey(tester, 'bar-home');
    expect(cardName(tester), 'Alice');
  });

  testWidgets('a name that isn\'t allowed can\'t be saved', (tester) async {
    final club = FakeClubApi();
    await openName(tester, club);
    for (final (typed, why) in [
      ('Earth Card 00000001', 'Your display name can\'t contain "Earth Card".'),
      ('a' * 31, 'Keep your display name to 30 characters.'),
    ]) {
      await tester.enterText(find.byKey(const Key('display-name')), typed);
      await tester.pump();
      expect(find.text(why), findsOneWidget);
      await tapKey(tester, 'save-name');
    }
    expect(club.calls.where((c) => c.startsWith('setDisplayName')), isEmpty);
  });

  testWidgets('not switched on yet: says so, and the app keeps working', (tester) async {
    await openName(tester, FakeClubApi()..step016Missing = true);
    await tester.enterText(find.byKey(const Key('display-name')), 'Ace');
    await tester.pump();
    await tapKey(tester, 'save-name');
    expect(find.text(displayNamesOff), findsOneWidget);
    expect(find.byType(DisplayNameScreen), findsOneWidget);
    await back(tester);
    await tapKey(tester, 'bar-home');
    expect(cardName(tester), 'Alice');
  });

  testWidgets('someone on hold can still change it', (tester) async {
    final club = FakeClubApi();
    await openName(tester, club, api: FakePointsApi()..frozen = true);
    await tester.enterText(find.byKey(const Key('display-name')), 'Ace');
    await tester.pump();
    await tapKey(tester, 'save-name');
    expect(club.displayName, 'Ace');
  });

  testWidgets('Confirm and History never show a display name', (tester) async {
    final api = FakePointsApi()
      ..scanned = {'ok': true, 'action': 'pay', 'amount': 5, 'other': 'Bob (Earth Card ID No. 00000002)', 'needs_pin': true};
    late void Function(String) feed;
    await start(tester, api, club: FakeClubApi()..displayName = 'Ace', scanner: (onCode) {
      feed = onCode;
      return const FakeCamera();
    });
    expect(cardName(tester), 'Ace');
    await tapKey(tester, 'see-all');
    expect(find.textContaining('Ace'), findsNothing);
    await back(tester);
    await tapKey(tester, 'bar-scan');
    feed(code);
    await tester.pumpAndSettle();
    expect(find.byType(ConfirmScreen), findsOneWidget);
    expect(find.text('To Bob (Earth Card ID No. 00000002)'), findsOneWidget);
    expect(find.textContaining('Ace'), findsNothing);
    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tapKey(tester, 'confirm');
    expect(find.text('Paid 5 points to Bob (Earth Card ID No. 00000002).'), findsOneWidget);
    expect(find.textContaining('Ace'), findsNothing);
  });
}

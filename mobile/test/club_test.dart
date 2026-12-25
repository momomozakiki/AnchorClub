import 'dart:async';

import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/element.dart';
import 'package:anchorclub_mobile/src/news_links.dart';
import 'package:anchorclub_mobile/src/screens/news_screen.dart';
import 'package:anchorclub_mobile/src/screens/offers_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_club_api.dart';
import 'harness.dart';

const welcome = Offer(id: 'o1', code: 'TESTCODE', description: 'Test offer', discount: '10%', elements: {ClubElement.earth});

void main() {
  group('links', () {
    List<String> links(String text) => [for (final p in linkParts(text)) if (p.link != null) p.text];

    test('web addresses only, without the end of the sentence', () {
      expect(links('See https://example.com/a?b=1. Or (http://example.org), ok'), ['https://example.com/a?b=1', 'http://example.org']);
      expect(linkParts('See https://example.com.').map((p) => p.text).join(), 'See https://example.com.');
      expect(links('HTTPS://EXAMPLE.COM'), ['HTTPS://EXAMPLE.COM']);
    });
    test('anything else stays plain text', () {
      for (final bad in [
        'javascript:alert(1)',
        'intent://scan/#Intent;scheme=zxing;end',
        'file:///sdcard/x',
        'tel:123',
        'example.com',
        'https://',
        'https://ex\u202eample.com',
        'https://anchorclub.com@evil.example',
        'https://anchorclub.com:443@evil.example/login',
      ]) {
        expect(links('x $bad y'), isEmpty, reason: bad);
        expect(linkParts('x $bad y').map((p) => p.text).join(), 'x $bad y');
        expect(safeLink(bad), isNull);
      }
    });
  });

  group('rows', () {
    test('news: pinned first, then newest; empty or odd values are fine', () {
      final posts = sortNews([
        {'title': 'Old', 'body': 'b', 'pinned': false, 'created_at': '2026-12-01T00:00:00Z'},
        {'title': 'New', 'body': 'b', 'pinned': null, 'created_at': '2026-12-20T00:00:00Z'},
        {'title': 'Pinned', 'body': 'b', 'pinned': true, 'created_at': 'not a date'},
        {'title': null, 'body': null},
      ].map(NewsPost.fromRow).nonNulls);
      expect([for (final p in posts) p.title], ['Pinned', 'New', 'Old']);
    });
    test('offers: discount, elements and missing values', () {
      final o = Offer.fromRow({
        'id': 1, 'code': 'A', 'discount_type': 'percentage', 'discount_value': '12.50',
        'elements': ['wood', 'air'], 'is_active': true,
      })!;
      expect(o.discount, '12.5%');
      expect(o.forText, 'For Wood');
      expect(o.isFor(ClubElement.wood, superAdmin: false), isTrue);
      expect(o.isFor(ClubElement.earth, superAdmin: false), isFalse);
      expect(o.isFor(null, superAdmin: false), isFalse);
      expect(o.isFor(null, superAdmin: true), isTrue);
      expect(formatDiscount('fixed', 5), r'$5.00');
      expect(formatDiscount('free', 5), '');
      expect(formatDiscount('percentage', null), '');
      final all = Offer.fromRow({'id': 'x', 'code': 'B', 'is_active': true})!;
      expect(all.isFor(null, superAdmin: false), isTrue);
      final off = Offer.fromRow({'id': 'x', 'code': 'B', 'is_active': false})!;
      expect(off.isFor(null, superAdmin: true), isFalse);
      expect(Offer.fromRow({'id': 'x'}), isNull);
    });
    test('unexpected server errors never show the server\'s words', () {
      expect(clubMessage('XX000'), 'Something went wrong. Please try again.');
      expect(clubMessage('42P01'), clubMessage('PGRST205'));
    });
  });

  testWidgets('News: order, pinned tag, date, and a link opens in the browser', (tester) async {
    final club = FakeClubApi()
      ..posts = [
        NewsPost(title: 'Second', body: 'Plain javascript:alert(1)', createdAt: DateTime(2026, 12, 2)),
        NewsPost(title: 'First', body: 'Go to https://example.com/x now', pinned: true, createdAt: DateTime(2026, 12, 1)),
      ];
    final opened = <Uri>[];
    await tester.pumpWidget(wrap(FakePointsApi(), NewsScreen(openLink: (u) async {
      opened.add(u);
      return true;
    }), club: club));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('First')).dy, lessThan(tester.getTopLeft(find.text('Second')).dy));
    expect(find.text('Pinned'), findsOneWidget);
    expect(find.text('1 Dec 2026'), findsOneWidget);

    final taps = <TapGestureRecognizer>[];
    for (final t in tester.widgetList<RichText>(find.byType(RichText))) {
      t.text.visitChildren((s) {
        if (s is TextSpan && s.recognizer is TapGestureRecognizer) taps.add(s.recognizer! as TapGestureRecognizer);
        return true;
      });
    }
    taps.single.onTap!();
    await tester.pump();
    expect(opened, [Uri.parse('https://example.com/x')]);
  });

  testWidgets('News: a failure can be tried again', (tester) async {
    final club = FakeClubApi()..failure = 'Couldn\'t reach AnchorClub.';
    await tester.pumpWidget(wrap(FakePointsApi(), const NewsScreen(), club: club));
    await tester.pumpAndSettle();
    expect(find.text('Couldn\'t reach AnchorClub.'), findsOneWidget);
    club.failure = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No news yet.'), findsOneWidget);
  });

  group('Offers', () {
    Widget offers(FakeClubApi club) => wrap(FakePointsApi(), const Scaffold(body: OffersScreen(superAdmin: false)), club: club);

    testWidgets('a double tap redeems once', (tester) async {
      final club = FakeClubApi()
        ..codes = [welcome, const Offer(id: 'o2', code: 'OTHER', elements: {ClubElement.fire})]
        ..gate = Completer();
      await tester.pumpWidget(offers(club));
      await tester.pumpAndSettle();
      expect(find.text('Code OTHER'), findsNothing, reason: 'not for this element');
      final button = find.byKey(const Key('redeem-o1'));
      await tester.tap(button);
      await tester.tap(button);
      await tester.pump();
      await tester.tap(button);
      club.gate!.complete();
      await tester.pumpAndSettle();
      expect(club.calls.where((c) => c.startsWith('redeem')), ['redeem:o1']);
      expect(find.text('Redeemed TESTCODE! Show this code at checkout.'), findsOneWidget);
      expect(find.text('Redeemed'), findsOneWidget);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
    });

    testWidgets('already redeemed elsewhere: says so and shows it', (tester) async {
      final club = FakeClubApi()..codes = [welcome];
      await tester.pumpWidget(offers(club));
      await tester.pumpAndSettle();
      club.redeemed.add('o1');
      await tester.tap(find.byKey(const Key('redeem-o1')));
      await tester.pumpAndSettle();
      expect(find.text('You have already redeemed this offer.'), findsOneWidget);
      expect(find.text('Redeemed'), findsOneWidget);
    });

    testWidgets('a failure shows the message, not a crash', (tester) async {
      await tester.pumpWidget(offers(FakeClubApi()..failure = 'Down.'));
      await tester.pumpAndSettle();
      expect(find.text('Down.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });
}

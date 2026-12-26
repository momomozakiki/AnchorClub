import 'dart:convert';
import 'dart:io';

import 'package:anchorclub_mobile/src/companies_api.dart';
import 'package:anchorclub_mobile/src/contact_links.dart';
import 'package:anchorclub_mobile/src/introductions_api.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/screens/business_screen.dart';
import 'package:anchorclub_mobile/src/screens/companies_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_companies_api.dart';
import 'fake_introductions_api.dart';
import 'harness.dart';

const _asked = Introduction(id: 'i1', kind: 'member', why: 'Both work on shop houses.', state: IntroductionState.answer, answerBy: '2027-01-25', from: 'Cai Helper', other: 'Ben Build');
const _met = Introduction(
    id: 'i2', kind: 'member', why: 'Both work on shop houses.', state: IntroductionState.met, answerBy: '2027-01-25', from: 'Cai Helper',
    other: 'Ben Build', name: 'Ben Registered', contact: Contact(whatsapp: '+65 8000 0002', email: 'ben@work.example'),
    myContact: Contact(phone: '+65 8000 0001'), canThank: true, canDeal: true);
const _pair = (introductionId: 'i2', other: 'Ben Registered', since: '2026-12-20');
const _deal = Deal(
    id: 'd1', no: 12, rev: 3, introductionId: 'i2', other: 'Ben Registered', what: 'Shop house renovation', amount: '12500.50', currency: 'SGD',
    day: '2026-12-24', by: 'other', state: 'confirm', history: [(at: null, by: 'other', action: 'recorded', note: '', amount: 'SGD 12,500.50')]);

void main() {
  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Finder key(String k) => find.byKey(Key(k));
  Future<void> type(WidgetTester tester, String k, String text) async {
    await tester.enterText(key(k), text);
    await tester.pumpAndSettle();
  }

  group('the same rules as the website and the database', () {
    test('amounts: exact or refused, never rounded', () {
      final sgd = testCurrencies[0], jpy = testCurrencies[1];
      for (final t in ['12500', '12,500.5', '0.01', '123456789012345.67']) {
        expect([t, amountProblem(t, sgd)], [t, null]);
      }
      for (final t in ['', '-5', '12.345', '1.234,50', '12,34', '1e5', 'SGD 5', '0', '0.00', '1234567890123456']) {
        expect([t, amountProblem(t, sgd) != null], [t, true]);
      }
      expect([amountProblem('150000', jpy), amountProblem('100.5', jpy)], [null, 'JPY has no cents. Type a whole number.']);
      expect([moneyText('1234567.89', 'SGD'), moneyText('150000', 'JPY'), moneyText('0.05', 'SGD')], ['SGD 1,234,567.89', 'JPY 150,000', 'SGD 0.05']);
    });
    test('phone numbers and email addresses in the words', () {
      for (final t in ['Call him on 8123 4567', 'ben@work.example', '+65-8123-4567']) {
        expect([t, tellsContact(t)], [t, true]);
      }
      for (final t in ['Built 2026-2027 for 1,500,000 dollars', 'Since 2026-12-26', 'on 26/12/2026, 3000 sq ft']) {
        expect([t, tellsContact(t)], [t, false]);
      }
    });
    test('what waits, in words', () {
      expect(waitingText((introductions: 1, deals: 0, any: true)), '1 introduction waits for you.');
      expect(waitingText((introductions: 2, deals: 1, any: true)), '2 introductions and 1 deal wait for you.');
    });
    test('an answer of the database is read as it is', () {
      final i = Introduction.fromJson(jsonDecode('{"id":"1","kind":"asked","why":"x","state":"over","over":"not_ahead","mine":true,"other":"Amy Law","answer_by":"2027-01-25"}') as Map<String, dynamic>);
      expect([i.title, i.status.tag, i.contact], ['Amy Law', 'Not this time', null]);
      expect(Introduction.fromJson({'id': '1', 'state': 'something new'}).state, IntroductionState.over);
      expect(Deal.fromJson({'id': '1', 'state': 'something new'}).locked, true);
    });
    test('the currencies come from the database step', () {
      final step = File('../supabase/migrations/020_introductions_deals.sql').readAsStringSync();
      for (final c in testCurrencies) {
        expect(step, contains('(\'${c.code}\', \'${c.label}\', ${c.decimals}, '));
      }
    });
  });

  test('ways to reach somebody: only what they shared', () {
    expect([for (final w in personWays(_met.contact!)) '${w.link}'],
        ['https://wa.me/6580000002?text=Hi%2C%20we%20were%20introduced%20on%20AnchorClub.', 'mailto:ben@work.example']);
  });

  testWidgets('asked: say yes with my own details, changed first', (tester) async {
    tall(tester);
    final api = FakeIntroductionsApi()..list = [_asked];
    await tester.pumpWidget(wrap(FakePointsApi(), const BusinessScreen(), introductions: api));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cai Helper would like to introduce you'), findsOneWidget);
    expect(key('deal-i1'), findsNothing);
    await tapKey(tester, 'yes-i1');
    expect(find.text('+65 8111 0009'), findsOneWidget);
    await type(tester, 'share-email', '');
    await type(tester, 'share-phone', '8111');
    await tapKey(tester, 'share-send');
    expect(find.textContaining('Check the phone number'), findsOneWidget);
    expect(api.calls, isEmpty);
    await type(tester, 'share-phone', '');
    await type(tester, 'share-whatsapp', '+65 8111 0010');
    await tapKey(tester, 'share-send');
    expect(api.calls, ['accept:i1']);
    expect(api.shared!.toJson(), {'phone': '', 'whatsapp': '+65 8111 0010', 'email': ''});
    expect(find.textContaining('You are introduced'), findsOneWidget);
  });

  testWidgets('a no asks once more, and a refusal is shown', (tester) async {
    tall(tester);
    final api = FakeIntroductionsApi()..list = [_asked];
    await tester.pumpWidget(wrap(FakePointsApi(), const BusinessScreen(), introductions: api));
    await tester.pumpAndSettle();
    await tapKey(tester, 'no-i1');
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(api.calls, isEmpty);
    api.next = PointsResult.failure('over', 'This introduction is over already.');
    await tapKey(tester, 'no-i1');
    await tapKey(tester, 'sure');
    expect(api.calls, ['close:i1']);
    expect(find.text('This introduction is over already.'), findsOneWidget);
  });

  testWidgets('introduced: reach them, say thank you, stop sharing', (tester) async {
    tall(tester);
    final api = FakeIntroductionsApi()..list = [_met];
    final opened = <Uri>[];
    await tester.pumpWidget(wrap(FakePointsApi(), BusinessScreen(openLink: (u) async { opened.add(u); return true; }), introductions: api));
    await tester.pumpAndSettle();
    expect(find.text('Ben Registered'), findsOneWidget);
    await tapKey(tester, 'reach-email-i2');
    expect('${opened.single}', 'mailto:ben@work.example');
    await tapKey(tester, 'thank-i2');
    await type(tester, 'words', 'Great match');
    await tapKey(tester, 'send-words');
    await tapKey(tester, 'stop-i2');
    await tapKey(tester, 'sure');
    expect(api.calls, ['thank:i2:Great match', 'close:i2']);
  });

  testWidgets('introduce two others: a company and a Card ID; a lost answer keeps the key', (tester) async {
    tall(tester);
    final api = FakeIntroductionsApi();
    await tester.pumpWidget(wrap(FakePointsApi(), const BusinessScreen(), introductions: api, companies: FakeCompaniesApi()));
    await tester.pumpAndSettle();
    await tapKey(tester, 'introduce');
    await tapKey(tester, 'intro-send');
    expect(find.textContaining('Choose a company'), findsOneWidget);
    await tapKey(tester, 'one-company');
    await type(tester, 'pick-search', 'lawyer');
    expect(key('pick-c2'), findsNothing);
    await tapKey(tester, 'pick-c1');
    await tester.tap(find.descendant(of: key('two'), matching: find.text('By Card ID')));
    await tester.pumpAndSettle();
    await type(tester, 'two-card', '00000012');
    await type(tester, 'two-name', 'Ben Tan');
    await type(tester, 'why', 'Call him on 8123 4567');
    await tapKey(tester, 'intro-send');
    expect(find.textContaining('Leave phone numbers'), findsOneWidget);
    await type(tester, 'why', 'Both work on shop houses.');
    api.next = PointsResult.failure('network', 'Couldn\'t reach AnchorClub.');
    await tapKey(tester, 'intro-send');
    expect(find.textContaining('Couldn\'t reach'), findsOneWidget);
    await tapKey(tester, 'intro-send');
    expect(api.calls, List.filled(2, 'start:{company: c1}:{card: 00000012, name: Ben Tan}:Both work on shop houses.'));
    expect(api.keys[0], api.keys[1]);
    expect(find.textContaining('Both are asked now'), findsOneWidget);
  });

  testWidgets('ask for the owner of a company, and not without the permission', (tester) async {
    tall(tester);
    final api = FakeIntroductionsApi();
    final companies = FakeCompaniesApi()..companies = [amyLaw, const Company(id: 'c9', mine: true, name: 'My own')];
    await tester.pumpWidget(wrap(FakePointsApi(), const CompaniesScreen(canAsk: true), introductions: api, companies: companies));
    await tester.pumpAndSettle();
    await tapKey(tester, 'company-c9');
    expect(find.text('Ask for an introduction'), findsNothing);
    await back(tester);
    await tapKey(tester, 'company-c1');
    await tester.tap(find.text('Ask for an introduction'));
    await tester.pumpAndSettle();
    expect(find.textContaining('To the owner of Amy Law LLC'), findsOneWidget);
    await type(tester, 'why', 'I need a contract checked.');
    await tapKey(tester, 'intro-send');
    expect(api.calls, ['start:me:{company: c1}:I need a contract checked.']);
    expect(api.shared!.email, 'me@home.example');
    await tester.pumpWidget(wrap(FakePointsApi(), const CompaniesScreen(), key: UniqueKey(), introductions: api, companies: companies));
    await tester.pumpAndSettle();
    await tapKey(tester, 'company-c1');
    expect(find.text('Ask for an introduction'), findsNothing);
  });

  testWidgets('a deal: check it, say what is wrong, confirm it, correct it', (tester) async {
    tall(tester);
    final api = FakeIntroductionsApi()
      ..list = [_met]
      ..pairs = [_pair]
      ..dealList = [_deal];
    await tester.pumpWidget(wrap(FakePointsApi(), const BusinessScreen(deals: true), introductions: api));
    await tester.pumpAndSettle();
    expect(find.text('SGD 12,500.50'), findsOneWidget);
    expect(find.textContaining('Ben Registered provides it, and you pay them.'), findsOneWidget);
    expect(key('cancel-d1'), findsNothing);
    await tapKey(tester, 'wrong-d1');
    await type(tester, 'words', 'It was 11,500');
    await tapKey(tester, 'send-words');
    await tapKey(tester, 'confirm-d1');
    expect(api.calls, ['wrong:d1:3:It was 11,500', 'confirm:d1:3:']);
    await tapKey(tester, 'correct-d1');
    await type(tester, 'deal-amount', '11500.555');
    await tapKey(tester, 'deal-send');
    expect(find.textContaining('at most 2 numbers'), findsOneWidget);
    await type(tester, 'deal-amount', '11500');
    await tapKey(tester, 'deal-send');
    expect(api.calls.last, 'deal:d1:i2');
    expect(api.draft, (what: 'Shop house renovation', amount: '11500', currency: 'SGD', day: '2026-12-24', iSold: false));
  });

  testWidgets('record a new deal; the day can\'t be before they met', (tester) async {
    tall(tester);
    final api = FakeIntroductionsApi()
      ..list = [_met]
      ..pairs = [_pair];
    await tester.pumpWidget(wrap(FakePointsApi(), const BusinessScreen(), introductions: api));
    await tester.pumpAndSettle();
    await tapKey(tester, 'deal-i2');
    await tapKey(tester, 'deal-send');
    expect(find.text('Say what the deal is for.'), findsOneWidget);
    expect(find.text('Say who provides it and gets paid.'), findsOneWidget);
    await type(tester, 'deal-what', 'Kitchen');
    await type(tester, 'deal-amount', '1,200.50');
    await tapKey(tester, 'seller-me');
    await tapKey(tester, 'deal-send');
    expect(api.draft, (what: 'Kitchen', amount: '1,200.50', currency: 'SGD', day: '2026-12-26', iSold: true));
    expect(dealProblems((what: 'abc', amount: '1', currency: 'SGD', day: '2026-12-19', iSold: true), testCurrencies, '2026-12-26', _pair.since).keys, ['day']);
  });

  group('both switches in both positions, in the whole app', () {
    const all = ['points.send', 'news.read', 'offers.use', 'companies.use'];
    Future<void> open(WidgetTester tester, List<String> perms, FakeIntroductionsApi api) =>
        start(tester, FakePointsApi()..permissions = perms, introductions: api);

    testWidgets('both on: one row, which says what waits', (tester) async {
      tall(tester);
      final api = FakeIntroductionsApi()..list = [_asked];
      await open(tester, [...all, 'introductions.use', 'deals.use'], api);
      expect(find.text('1 introduction waits for you.'), findsOneWidget);
      await tapKey(tester, 'business');
      expect(key('introduce'), findsOneWidget);
    });
    testWidgets('both off: gone, unless there is something from before', (tester) async {
      tall(tester);
      final api = FakeIntroductionsApi()
        ..canStart = false
        ..canRecord = false;
      await open(tester, all, api);
      expect(key('business'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      api.list = [_asked, _met];
      await open(tester, all, api);
      await tapKey(tester, 'business');
      expect(key('introductions-off'), findsOneWidget);
      expect([key('introduce'), key('yes-i1')], everyElement(findsNothing));
      expect([key('no-i1'), key('stop-i2')], everyElement(findsOneWidget));
      await tester.tap(find.text('Deals'));
      await tester.pumpAndSettle();
      expect(key('deals-off'), findsOneWidget);
      expect(key('record-deal'), findsNothing);
    });
    testWidgets('only deals on: it opens on the deals', (tester) async {
      tall(tester);
      await open(tester, [...all, 'deals.use'], FakeIntroductionsApi()..pairs = [_pair]);
      await tapKey(tester, 'business');
      expect(key('record-deal'), findsOneWidget);
    });
    testWidgets('a database without step 020: nothing shows', (tester) async {
      tall(tester);
      await open(tester, all, FakeIntroductionsApi()..missing = true);
      expect(key('business'), findsNothing);
      expect(key('companies'), findsOneWidget);
    });
  });
}

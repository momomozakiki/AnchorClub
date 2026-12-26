import 'dart:convert';
import 'dart:io';

import 'package:anchorclub_mobile/src/companies_api.dart';
import 'package:anchorclub_mobile/src/company_search.dart';
import 'package:anchorclub_mobile/src/contact_links.dart';
import 'package:anchorclub_mobile/src/screens/companies_screen.dart';
import 'package:anchorclub_mobile/src/screens/company_form_screen.dart';
import 'package:anchorclub_mobile/src/screens/company_screen.dart';
import 'package:anchorclub_mobile/src/screens/my_companies_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';
import 'fake_companies_api.dart';
import 'harness.dart';

void main() {
  group('finding a company, by the same cases as the website', () {
    final cases = jsonDecode(File('../tests/company-search-cases.json').readAsStringSync()) as Map<String, dynamic>;
    // The real types of business, from the database step.
    final step = File('../supabase/migrations/018_member_companies.sql').readAsStringSync();
    final fields = [
      for (final m in RegExp(r"^  \('([a-z_]+)',\s+'([^']*)',\s+'([^']*)', \d+\)", multiLine: true).allMatches(step))
        CompanyField(m[1]!, m[2]!, m[3]!),
    ];
    final companies = [for (final c in cases['companies'] as List) Company.fromJson(c as Map<String, dynamic>)];
    test('all 24 types were read', () => expect(fields.length, 24));
    for (final s in cases['searches'] as List) {
      test('"${s['typed']}" ${s['field'] ?? ''}', () {
        final found = searchCompanies(companies, fields, s['typed'] as String, s['field'] as String? ?? '');
        expect([for (final c in found) c.name], s['finds']);
      });
    }
  });

  test('contact links: only what is filled in, and only safe ones', () {
    expect([for (final w in contactWays(amyLaw)) '${w.link}'], [
      'https://wa.me/6581110002?text=Hi%2C%20I%20found%20Amy%20Law%20LLC%20on%20AnchorClub.',
      'tel:+6581110001',
      'mailto:hello@amylaw.example',
      'https://www.amylaw.example',
    ]);
    expect(contactWays(const Company(website: 'javascript:alert(1)')), isEmpty);
    expect(contactWays(const Company(website: 'https://club.example@evil.example')), isEmpty);
  });

  test('a company goes to the server and comes back the same', () {
    final back = Company.fromJson(jsonDecode(jsonEncode(amyLaw.toJson())) as Map<String, dynamic>);
    expect(back.toJson(), amyLaw.toJson());
  });

  test('the owner reads where the company stands', () {
    String text(OwnCompany c) => '${c.status.tag}: ${c.status.text}';
    expect(text(const OwnCompany(id: '1', live: amyLaw, state: CompanyState.approved)), contains('can find this company'));
    expect(text(const OwnCompany(id: '1', draft: amyLaw, state: CompanyState.waiting)), contains('can\'t see it yet'));
    expect(text(const OwnCompany(id: '1', live: amyLaw, draft: gia, state: CompanyState.waiting)), contains('still see the earlier version'));
    expect(text(const OwnCompany(id: '1', draft: amyLaw, state: CompanyState.returned, note: 'Why?')), contains('Why?'));
    expect(text(const OwnCompany(id: '1', live: amyLaw, state: CompanyState.approved, hidden: true)), startsWith('Hidden'));
  });

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Finder key(String k) => find.byKey(Key(k));

  testWidgets('search, choose a type, open one and contact it', (tester) async {
    tall(tester);
    final api = FakeCompaniesApi();
    await tester.pumpWidget(wrap(FakePointsApi(), const CompaniesScreen(), companies: api));
    await tester.pumpAndSettle();
    expect(find.text('2 companies'), findsOneWidget);
    expect(find.textContaining('8111'), findsNothing);
    await tester.enterText(key('company-search'), 'Lawyers');
    await tester.pumpAndSettle();
    expect([key('company-c1').evaluate().length, key('company-c2').evaluate().length], [1, 0]);
    await tester.enterText(key('company-search'), 'plumber');
    await tester.pumpAndSettle();
    expect(find.textContaining('No company matches'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All types (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food and drink (1)').last);
    await tester.pumpAndSettle();
    expect([key('company-c1').evaluate().length, key('company-c2').evaluate().length], [0, 1]);
    expect(api.calls, ['list'], reason: 'contact details are asked only when a company is opened');
    await tapKey(tester, 'company-c2');
    expect(api.calls, ['list', 'open:c2']);
    expect([key('contact-whatsapp').evaluate().length, key('contact-call').evaluate().length], [1, 0]);
  });

  testWidgets('a contact button opens the right app, and says so when there is none', (tester) async {
    tall(tester);
    final opened = <Uri>[];
    var works = true;
    await tester.pumpWidget(wrap(
        FakePointsApi(),
        CompanyScreen(
            id: 'c1',
            fields: testFields,
            openLink: (u) async {
              opened.add(u);
              return works;
            }),
        companies: FakeCompaniesApi()));
    await tester.pumpAndSettle();
    expect(find.text('Contact: Amy Tan'), findsOneWidget);
    await tapKey(tester, 'contact-call');
    expect('${opened.single}', 'tel:+6581110001');
    works = false;
    await tapKey(tester, 'contact-email');
    expect(find.text('Couldn\'t open Email. Use hello@amylaw.example instead.'), findsOneWidget);
  });

  testWidgets('a company that has gone, or no connection, says so', (tester) async {
    final api = FakeCompaniesApi()..companies = [];
    await tester.pumpWidget(wrap(FakePointsApi(), const CompanyScreen(id: 'c1', fields: testFields), companies: api));
    await tester.pumpAndSettle();
    expect(find.text('This company isn\'t listed any more.'), findsOneWidget);
    await tester.pumpWidget(wrap(FakePointsApi(), const CompaniesScreen(), companies: FakeCompaniesApi()..failure = 'Down.'));
    await tester.pumpAndSettle();
    expect(find.text('Down.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('list a company: mend what is missing, then it waits', (tester) async {
    tall(tester);
    final api = FakeCompaniesApi();
    await tester.pumpWidget(wrap(FakePointsApi(), const MyCompaniesScreen(), companies: api));
    await tester.pumpAndSettle();
    await tapKey(tester, 'add-company');
    await tapKey(tester, 'save-company');
    expect(find.text('Choose at least one.'), findsOneWidget);
    expect(find.text('Give at least one: phone, WhatsApp, email or website.'), findsOneWidget);
    expect(api.calls, ['mine']);
    await tester.enterText(key('company-name'), ' Amy Law ');
    for (final f in ['legal', 'food', 'construction']) {
      await tapKey(tester, 'field-$f');
    }
    await tapKey(tester, 'field-other'); // a fourth can't be chosen
    await tapKey(tester, 'field-food');
    await tester.enterText(key('company-about'), 'Contracts for small businesses.');
    await tester.enterText(key('service-0'), 'Contract review');
    await tapKey(tester, 'add-service');
    await tapKey(tester, 'add-service');
    await tester.enterText(key('service-1'), 'Not this one');
    await tester.enterText(key('service-2'), 'Wills');
    await tester.tap(find.byTooltip('Remove service 2'));
    await tester.pumpAndSettle();
    await tester.enterText(key('company-whatsapp'), '8111 0002');
    await tapKey(tester, 'save-company');
    expect(find.textContaining('Start with + and the country code'), findsWidgets);
    await tester.enterText(key('company-whatsapp'), '+65 8111 0002');
    await tapKey(tester, 'save-company');
    expect(api.calls, ['mine', 'save:null', 'mine']);
    final c = api.saved!;
    expect([c.name, c.fields, [for (final s in c.services) s.name], c.whatsapp, c.phone],
        ['Amy Law', ['legal', 'construction'], ['Contract review', 'Wills'], '+65 8111 0002', '']);
    expect(find.byType(CompanyFormScreen), findsNothing);
    expect(find.text('Waiting for a check. Members can\'t see it yet.'), findsOneWidget);
    expect(find.textContaining('Sent. Staff check it'), findsOneWidget);
  });

  testWidgets('a refused save keeps what was typed, and leaving asks first', (tester) async {
    tall(tester);
    final api = FakeCompaniesApi()..own = [const OwnCompany(id: 'c1', live: amyLaw, state: CompanyState.approved)];
    await tester.pumpWidget(wrap(FakePointsApi(), const MyCompaniesScreen(), companies: api));
    await tester.pumpAndSettle();
    await tapKey(tester, 'edit-c1');
    expect(find.text('Within 3 days'), findsOneWidget);
    await tester.enterText(key('company-name'), 'Another name');
    api.failure = 'You have already listed a company with this name.';
    await tapKey(tester, 'save-company');
    expect(find.text(api.failure!), findsOneWidget);
    expect(find.text('Another name'), findsOneWidget);
    await back(tester);
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.byType(CompanyFormScreen), findsOneWidget);
    await back(tester);
    await tapKey(tester, 'leave');
    expect(find.byType(CompanyFormScreen), findsNothing);
  });

  testWidgets('hide, drop a change and delete', (tester) async {
    tall(tester);
    final api = FakeCompaniesApi()
      ..own = [const OwnCompany(id: 'c1', live: amyLaw, draft: gia, state: CompanyState.returned, note: 'Please name the licence.')];
    await tester.pumpWidget(wrap(FakePointsApi(), const MyCompaniesScreen(), companies: api));
    await tester.pumpAndSettle();
    expect(find.textContaining('Please name the licence.'), findsOneWidget);
    await tapKey(tester, 'hide-c1');
    await tapKey(tester, 'drop-c1');
    await tapKey(tester, 'sure');
    expect(api.saved!.name, 'Amy Law LLC');
    await tapKey(tester, 'delete-c1');
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(api.own, isNotEmpty);
    await tapKey(tester, 'delete-c1');
    await tapKey(tester, 'sure');
    expect(api.calls.where((c) => c != 'mine'), ['show:c1:false', 'save:c1', 'delete:c1']);
    expect(find.text('List my company'), findsOneWidget);
  });
}

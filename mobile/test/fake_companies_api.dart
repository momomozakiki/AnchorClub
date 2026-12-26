import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/companies_api.dart';

const testFields = [
  CompanyField('legal', 'Legal', 'lawyer law firm'),
  CompanyField('construction', 'Construction and renovation', 'contractor builder'),
  CompanyField('food', 'Food and drink', 'restaurant catering'),
  CompanyField('other', 'Other'),
];

const amyLaw = Company(
  id: 'c1',
  name: 'Amy Law LLC',
  fields: ['legal'],
  about: 'Contracts for small businesses.',
  services: [(name: 'Contract review', about: 'Within 3 days'), (name: 'Wills', about: '')],
  area: 'Singapore',
  contactName: 'Amy Tan',
  phone: '+65 8111 0001',
  whatsapp: '+65 8111 0002',
  email: 'hello@amylaw.example',
  website: 'https://www.amylaw.example',
);
const gia = Company(
  id: 'c2',
  name: 'Gia Catering',
  fields: ['food'],
  about: 'Indonesian buffet.',
  services: [(name: 'Buffet', about: '')],
  whatsapp: '+65 8111 0003',
);

/// A small in-memory stand-in. The rules themselves are tested on the database.
class FakeCompaniesApi implements CompaniesApi {
  final calls = <String>[];
  List<Company> companies = [amyLaw, gia];
  List<OwnCompany> own = [];
  int limit = 5;

  /// Every call fails with this message while it is set.
  String? failure;
  Company? saved;
  CompanyState answer = CompanyState.waiting;

  void _call(String name) {
    calls.add(name);
    if (failure != null) throw ClubError(failure!);
  }

  @override
  Future<({List<CompanyField> fields, List<Company> companies})> list() async {
    _call('list');
    return (fields: testFields, companies: companies);
  }

  @override
  Future<Company> open(String id) async {
    _call('open:$id');
    return companies.firstWhere((c) => c.id == id, orElse: () => throw const ClubError('This company isn\'t listed any more.'));
  }

  @override
  Future<({List<CompanyField> fields, int limit, List<OwnCompany> companies})> mine() async {
    _call('mine');
    return (fields: testFields, limit: limit, companies: own);
  }

  @override
  Future<CompanyState> save(String? id, Company company) async {
    _call('save:$id');
    saved = company;
    if (id == null) own = [...own, OwnCompany(id: 'new', draft: company, state: answer)];
    return answer;
  }

  @override
  Future<void> show(String id, bool show) async => _call('show:$id:$show');

  @override
  Future<void> delete(String id) async {
    _call('delete:$id');
    own = [for (final c in own) if (c.id != id) c];
  }
}

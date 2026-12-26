import 'package:supabase_flutter/supabase_flutter.dart';

import 'club_api.dart';
import 'server_message.dart';

/// A type of business. [words] is what else people type when they look for it ("lawyer" for Legal).
class CompanyField {
  const CompanyField(this.key, this.label, [this.words = '']);
  final String key;
  final String label;
  final String words;
}

typedef Service = ({String name, String about});

/// A company as its owner typed it. Every contact detail that is filled in is shown to members.
/// In the list the contact details are empty: they come when a company is opened.
class Company {
  const Company({
    this.id = '',
    this.mine = false,
    this.name = '',
    this.fields = const [],
    this.about = '',
    this.services = const [],
    this.area = '',
    this.contactName = '',
    this.phone = '',
    this.whatsapp = '',
    this.email = '',
    this.website = '',
  });

  factory Company.fromJson(Map<String, dynamic> r) {
    final services = r['services'], fields = r['fields'];
    return Company(
      id: _text(r['id']),
      mine: r['mine'] == true,
      name: _text(r['name']),
      fields: [if (fields is List) for (final f in fields) '$f'],
      about: _text(r['about']),
      services: [
        if (services is List)
          for (final s in services)
            if (s is Map) (name: _text(s['name']), about: _text(s['about'])),
      ],
      area: _text(r['area']),
      contactName: _text(r['contact_name']),
      phone: _text(r['phone']),
      whatsapp: _text(r['whatsapp']),
      email: _text(r['email']),
      website: _text(r['website']),
    );
  }

  final String id;
  final bool mine;
  final String name;
  final List<String> fields;
  final String about;
  final List<Service> services;
  final String area;
  final String contactName;
  final String phone;
  final String whatsapp;
  final String email;
  final String website;

  /// As company_save() wants it. The database tidies and checks it.
  Map<String, dynamic> toJson() => {
        'name': name,
        'fields': fields,
        'about': about,
        'services': [for (final s in services) {'name': s.name, 'about': s.about}],
        'area': area,
        'contact_name': contactName,
        'phone': phone,
        'whatsapp': whatsapp,
        'email': email,
        'website': website,
      };
}

enum CompanyState { waiting, approved, returned }

/// One of the member's own companies, on view or not.
class OwnCompany {
  const OwnCompany({required this.id, this.live, this.draft, required this.state, this.note = '', this.hidden = false});

  /// Null when there is no version at all to show.
  static OwnCompany? fromJson(Map<String, dynamic> r) {
    Company? version(Object? v) => v is Map ? Company.fromJson(Map<String, dynamic>.from(v)) : null;
    final live = version(r['live']), draft = version(r['draft']);
    if (live == null && draft == null) return null;
    return OwnCompany(
      id: _text(r['id']),
      live: live,
      draft: draft,
      state: CompanyState.values.asNameMap()[r['state']] ?? CompanyState.waiting,
      note: _text(r['note']),
      hidden: r['hidden'] == true,
    );
  }

  final String id;

  /// What members see: the last version staff approved.
  final Company? live;

  /// What the owner sent and staff haven't approved.
  final Company? draft;
  final CompanyState state;

  /// Why staff sent it back or took it down.
  final String note;

  /// The owner took it off view themselves.
  final bool hidden;

  Company get latest => draft ?? live!;

  /// Where it stands, in the same words as the website (ownStatus in src/domain/companies.ts).
  ({String tag, String text}) get status {
    final why = note.isEmpty ? '' : ' Staff wrote: “$note”';
    if (state == CompanyState.returned) {
      return live == null
          ? (tag: 'Sent back', text: 'Members can\'t see this company.$why Change it and send it again.')
          : (
              tag: 'Change sent back',
              text: 'Your change wasn\'t approved.$why '
                  '${hidden ? 'The company is hidden.' : 'Members still see the earlier version.'}'
            );
    }
    final waits = state == CompanyState.waiting;
    if (hidden) {
      return (
        tag: 'Hidden',
        text: 'You hid this company, so members can\'t see it.${waits ? ' Your latest version is waiting for a check.' : ''}'
      );
    }
    if (waits) {
      return live == null
          ? (tag: 'Waiting', text: 'Waiting for a check. Members can\'t see it yet.')
          : (tag: 'Change waiting', text: 'Your change is waiting for a check. Members still see the earlier version.');
    }
    return (tag: 'On the list', text: 'Members can find this company.');
  }
}

String _text(Object? v) => v == null ? '' : '$v'.trim();

const companiesOff = 'Member companies aren\'t switched on yet. Please try again later.';

/// Member companies. Every call throws a [ClubError] when it can't answer. Staff check companies on the website.
abstract class CompaniesApi {
  Future<({List<CompanyField> fields, List<Company> companies})> list();

  /// One company with its contact details.
  Future<Company> open(String id);
  Future<({List<CompanyField> fields, int limit, List<OwnCompany> companies})> mine();

  /// Without [id]: a new company. Answers approved when nothing in it needs a check.
  Future<CompanyState> save(String? id, Company company);
  Future<void> show(String id, bool show);
  Future<void> delete(String id);
}

class SupabaseCompaniesApi implements CompaniesApi {
  SupabaseCompaniesApi(this.client);
  final SupabaseClient client;

  /// The functions of database step 018 answer {ok, message, ...}.
  Future<Map<String, dynamic>> _ask(String fn, [Map<String, dynamic>? params]) async {
    final Object? r;
    try {
      r = await client.rpc(fn, params: params);
    } on PostgrestException catch (e) {
      throw ClubError(serverMessage(e.code, notReady: companiesOff));
    } catch (_) {
      throw const ClubError(noConnection);
    }
    if (r is! Map || r['ok'] != true) {
      final message = r is Map ? _text(r['message']) : '';
      throw ClubError(message.isEmpty ? serverMessage(null) : message);
    }
    return Map<String, dynamic>.from(r);
  }

  static Iterable<Map<String, dynamic>> _rows(Object? list) =>
      list is List ? list.whereType<Map>().map((m) => Map<String, dynamic>.from(m)) : const [];

  static List<CompanyField> _fields(Map<String, dynamic> r) =>
      [for (final f in _rows(r['fields'])) CompanyField(_text(f['key']), _text(f['label']), _text(f['words']))];

  @override
  Future<({List<CompanyField> fields, List<Company> companies})> list() async {
    final r = await _ask('companies_list');
    return (fields: _fields(r), companies: _rows(r['companies']).map(Company.fromJson).toList());
  }

  @override
  Future<Company> open(String id) async {
    final r = await _ask('company_open', {'target': id});
    return Company.fromJson(Map<String, dynamic>.from(r['company'] as Map));
  }

  @override
  Future<({List<CompanyField> fields, int limit, List<OwnCompany> companies})> mine() async {
    final r = await _ask('my_companies');
    return (
      fields: _fields(r),
      limit: (r['limit'] as num?)?.toInt() ?? 1,
      companies: _rows(r['companies']).map(OwnCompany.fromJson).nonNulls.toList(),
    );
  }

  @override
  Future<CompanyState> save(String? id, Company company) async {
    final r = await _ask('company_save', {'target': id, 'content': company.toJson()});
    return r['state'] == 'approved' ? CompanyState.approved : CompanyState.waiting;
  }

  @override
  Future<void> show(String id, bool show) => _ask('company_show', {'target': id, 'show': show});

  @override
  Future<void> delete(String id) => _ask('company_delete', {'target': id});
}

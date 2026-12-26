import 'companies_api.dart';

/// Finding a company in the list, by the same rule as searchCompanies() on the website
/// (tests/company-search-cases.json holds the cases both must pass).
List<Company> searchCompanies(List<Company> list, List<CompanyField> fields, String typed, [String field = '']) {
  final words = _plain(typed).split(RegExp(r'[^\p{L}\p{N}&+]+', unicode: true)).where((w) => w.isNotEmpty).toList();
  // "lawyers" also finds "lawyer".
  bool has(String text) => words.every((w) =>
      text.contains(w) || (w.length > 3 && w.endsWith('s') && text.contains(w.substring(0, w.length - 1))));
  final first = <Company>[], then = <Company>[];
  for (final c in list) {
    if (field.isNotEmpty && !c.fields.contains(field)) continue;
    final main = _plain([
      c.name,
      for (final f in fields)
        if (c.fields.contains(f.key)) '${f.label} \n ${f.words}',
      for (final s in c.services) s.name,
    ].join(' \n '));
    if (has(main)) {
      first.add(c);
    } else if (has('$main \n ${_plain([c.about, c.area, for (final s in c.services) s.about].join(' \n '))}')) {
      then.add(c);
    }
  }
  return [...first, ...then];
}

/// The types of business that have a company, with how many, in the club's order.
List<({CompanyField field, int count})> fieldCounts(List<Company> list, List<CompanyField> fields) => [
      for (final f in fields)
        if (list.where((c) => c.fields.contains(f.key)).length case final n when n > 0) (field: f, count: n),
    ];

List<String> fieldLabels(List<String> keys, List<CompanyField> fields) =>
    [for (final f in fields) if (keys.contains(f.key)) f.label];

const _accents = {
  'a': 'àáâãäåāăąảạấầẩẫậắằẳẵặ',
  'c': 'çćč',
  'e': 'èéêëēęěẻẽẹếềểễệ',
  'i': 'ìíîïīỉĩị',
  'n': 'ñńň',
  'o': 'òóôõöōőỏọốồổỗộơớờởỡợ',
  's': 'śšş',
  'u': 'ùúûüūůűủũụưứừửữự',
  'y': 'ýÿỳỷỹỵ',
  'z': 'źżž',
};
final _base = {for (final e in _accents.entries) for (final ch in e.value.split('')) ch: e.key};

/// Small letters without accents, so "cafe" finds "Café".
String _plain(String s) {
  final out = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    if (r >= 0x300 && r <= 0x36f) continue; // an accent written as its own character
    final ch = String.fromCharCode(r);
    out.write(_base[ch] ?? ch);
  }
  return out.toString();
}

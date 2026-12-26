import 'package:supabase_flutter/supabase_flutter.dart';

import 'club_api.dart';
import 'points_api.dart';
import 'rewards_api.dart' show dayText;
import 'server_message.dart';

/// What a member shares at their own yes. Empty boxes are not shared.
class Contact {
  const Contact({this.phone = '', this.whatsapp = '', this.email = ''});

  static Contact? fromJson(Object? r) =>
      r is Map ? Contact(phone: _text(r['phone']), whatsapp: _text(r['whatsapp']), email: _text(r['email'])) : null;

  final String phone;
  final String whatsapp;
  final String email;

  Map<String, dynamic> toJson() => {'phone': phone, 'whatsapp': whatsapp, 'email': email};

  /// What to mend, or null, in the words of the website. The database checks it again.
  String? get problem {
    if (phone.isNotEmpty && !isFullPhone(phone)) return 'Check the phone number. Start with + and the country code, like +65 8123 4567.';
    if (whatsapp.isNotEmpty && !isFullPhone(whatsapp)) return 'Check the WhatsApp number. Start with + and the country code, like +65 8123 4567.';
    if (email.isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) return 'Check the email address.';
    if (phone.isEmpty && whatsapp.isEmpty && email.isEmpty) return 'Give at least one way to reach you: phone, WhatsApp or email.';
    return null;
  }
}

bool isFullPhone(String p) =>
    RegExp(r'^\+[0-9 ().-]+$').hasMatch(p) && RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(p.replaceAll(RegExp('[^0-9]'), ''));

/// A member as somebody else points to them: through their company, or by Card ID and name.
sealed class Who {
  const Who();
  Map<String, dynamic> toJson();
}

class ByCompany extends Who {
  const ByCompany(this.id, this.name);
  final String id;
  final String name;
  @override
  Map<String, dynamic> toJson() => {'company': id};
}

class ByCard extends Who {
  const ByCard(this.card, this.name);
  final String card;
  final String name;
  @override
  Map<String, dynamic> toJson() => {'card': card, 'name': name};
}

/// answer: this member's yes or no is awaited. waiting: somebody else's is.
enum IntroductionState { answer, waiting, met, over }

/// One introduction, as far as this member may see it.
class Introduction {
  const Introduction({
    required this.id,
    this.kind = 'member',
    this.why = '',
    required this.state,
    this.over = '',
    this.note = '',
    this.answerBy = '',
    this.mine = false,
    this.from = '',
    this.two,
    this.thanks = const [],
    this.other = '',
    this.name = '',
    this.contact,
    this.away = false,
    this.myContact,
    this.canThank = false,
    this.thanked = false,
    this.canDeal = false,
  });

  factory Introduction.fromJson(Map<String, dynamic> r) => Introduction(
        id: _text(r['id']),
        kind: _text(r['kind']),
        why: _text(r['why']),
        // A state this version doesn't know can't be answered.
        state: IntroductionState.values.asNameMap()[r['state']] ?? IntroductionState.over,
        over: _text(r['over']),
        note: _text(r['note']),
        answerBy: _text(r['answer_by']),
        mine: r['mine'] == true,
        from: _text(r['from']),
        two: r['two'] is List ? [for (final t in r['two'] as List) '$t'] : null,
        thanks: [for (final t in _rows(r['thanks'])) (who: _text(t['who']), words: _text(t['words']))],
        other: _text(r['other']),
        name: _text(r['name']),
        contact: Contact.fromJson(r['contact']),
        away: r['away'] == true,
        myContact: Contact.fromJson(r['my_contact']),
        canThank: r['can_thank'] == true,
        thanked: r['thanked'] == true,
        canDeal: r['can_deal'] == true,
      );

  final String id;

  /// club: by staff. member: by a member, for two others. asked: by one of the two.
  final String kind;
  final String why;
  final IntroductionState state;
  final String over;
  final String note;
  final String answerBy;

  /// This member started it.
  final bool mine;
  final String from;

  /// Only for somebody who introduced two others.
  final List<String>? two;
  final List<({String who, String words})> thanks;

  /// Only for one of the two: what may be seen at once, and (after both said yes) the whole name and the details.
  final String other;
  final String name;
  final Contact? contact;
  final bool away;
  final Contact? myContact;
  final bool canThank;
  final bool thanked;
  final bool canDeal;

  String get title => two != null
      ? (two!.isEmpty ? 'Two former members' : two!.join(' and '))
      : name.isNotEmpty
          ? name
          : other;

  /// Where it stands, in the words of the website (introductionWords in src/domain/introductions.ts).
  ({String tag, String text}) get status {
    final club = kind == 'club';
    switch (state) {
      case IntroductionState.answer:
        return (
          tag: 'Your answer?',
          text: kind == 'asked'
              ? '$from asks to be introduced to you.'
              : '$from${club ? ', for the club,' : ''} would like to introduce you to each other.'
        );
      case IntroductionState.waiting:
        return (
          tag: 'Waiting',
          text: two != null
              ? 'Both are asked. You see here when they have met.'
              : 'You said yes. As soon as they do too, you get each other\'s details.'
        );
      case IntroductionState.met:
        return (
          tag: 'Introduced',
          text: two != null
              ? 'Both said yes, and they have each other\'s details.'
              : away
                  ? 'Their details can\'t be shown at the moment.'
                  : kind == 'asked' || mine
                      ? 'You both said yes.'
                      : 'Introduced by $from${club ? ', for the club' : ''}.'
        );
      case IntroductionState.over:
        return switch (over) {
          'stopped' => (tag: 'Stopped', text: 'The club stopped this introduction.${note.isEmpty ? '' : ' Staff wrote: “$note”'}'),
          'ended' => (tag: 'Ended', text: 'Contact details are no longer shared.'),
          'by_me' => (tag: 'Ended', text: mine ? 'You took it back.' : 'You said no. Nobody was told that it was you.'),
          _ => (tag: 'Not this time', text: 'It didn\'t go ahead: somebody couldn\'t, or didn\'t answer in time.'),
        };
    }
  }
}

typedef IntroductionsHome = ({bool canStart, List<Introduction> list});

typedef Currency = ({String code, String label, int decimals});

/// What is typed for a deal. The amount stays text from end to end, so no cent is lost to rounding.
typedef DealDraft = ({String what, String amount, String currency, String day, bool? iSold});

/// A deal as one of its two members sees it.
class Deal {
  const Deal({
    required this.id,
    this.no = 0,
    this.rev = 1,
    this.introductionId = '',
    this.other = '',
    this.what = '',
    this.amount = '',
    this.currency = '',
    this.day = '',
    this.iSold = false,
    this.by = 'me',
    this.state = 'waiting',
    this.saidWrong = false,
    this.settled = false,
    this.note = '',
    this.locked = false,
    this.canCancel = false,
    this.history = const [],
  });

  factory Deal.fromJson(Map<String, dynamic> r) => Deal(
        id: _text(r['id']),
        no: (r['no'] as num?)?.toInt() ?? 0,
        rev: (r['rev'] as num?)?.toInt() ?? 0,
        introductionId: _text(r['introduction_id']),
        other: _text(r['other']),
        what: _text(r['what']),
        amount: _text(r['amount']),
        currency: _text(r['currency']),
        day: _text(r['day']),
        iSold: r['i_sold'] == true,
        by: _text(r['by']),
        state: _text(r['state']),
        saidWrong: r['said_wrong'] == true,
        settled: r['settled'] == true,
        note: _text(r['note']),
        locked: r['locked'] != false,
        canCancel: r['can_cancel'] == true,
        history: [
          for (final h in _rows(r['history']))
            (
              at: DateTime.tryParse(_text(h['at']))?.toLocal(),
              by: _text(h['by']),
              action: _text(h['action']),
              note: _text(h['note']),
              amount: h['terms'] is Map ? moneyText(_text((h['terms'] as Map)['amount']), _text((h['terms'] as Map)['currency'])) : '',
            ),
        ],
      );

  final String id;
  final int no;

  /// Goes up with every change, so nobody confirms what they didn't see.
  final int rev;
  final String introductionId;
  final String other;
  final String what;
  final String amount;
  final String currency;
  final String day;
  final bool iSold;
  final String by;

  /// confirm (this member has to look at it), waiting, wrong, confirmed or cancelled.
  final String state;
  final bool saidWrong;
  final bool settled;
  final String note;
  final bool locked;
  final bool canCancel;
  final List<({DateTime? at, String by, String action, String note, String amount})> history;

  String get number => 'D-${'$no'.padLeft(6, '0')}';

  /// In the words of the website (dealWords in src/domain/introductions.ts).
  ({String tag, String text}) get status => switch (state) {
        'confirm' => (tag: 'Please check', text: '${by == 'club' ? 'The club' : other} recorded this. Is it right?'),
        'waiting' => (tag: 'Waiting', text: 'Waiting for $other to confirm it.'),
        'wrong' => (tag: 'Not agreed', text: '${saidWrong ? 'You' : other} wrote that it isn\'t right: “$note”${saidWrong ? '' : ' You can correct it.'}'),
        'confirmed' => (tag: 'Confirmed', text: settled ? 'Confirmed by the club.${note.isEmpty ? '' : ' “$note”'}' : 'You both confirmed it.'),
        _ => (tag: 'Cancelled', text: 'This record doesn\'t count.${note.isEmpty ? '' : ' “$note”'}'),
      };

  /// One step of the history, in words.
  String stepText(({DateTime? at, String by, String action, String note, String amount}) h) {
    final who = switch (h.by) { 'me' => 'You', 'club' => 'The club', _ => other };
    final did = switch (h.action) {
      'recorded' => 'recorded it',
      'corrected' => 'corrected it',
      'confirmed' => 'confirmed it',
      'wrong' => 'wrote that it isn\'t right',
      'cancelled' => 'cancelled it',
      'settled' => 'confirmed it for the club',
      _ => h.action,
    };
    return '$who $did${h.amount.isEmpty ? '' : ': ${h.amount}'}${h.note.isEmpty ? '' : ' (“${h.note}”)'}';
  }
}

typedef Pair = ({String introductionId, String other, String since});
typedef DealsHome = ({bool canRecord, String today, List<Currency> currencies, List<Pair> pairs, List<Deal> deals});

/// How many things wait for this member, and whether there is anything to see while a switch is off.
typedef Business = ({int introductions, int deals, bool any});

/// "1 introduction and 2 deals wait for you."
String waitingText(Business b) {
  final parts = [
    if (b.introductions > 0) '${b.introductions} ${b.introductions == 1 ? 'introduction' : 'introductions'}',
    if (b.deals > 0) '${b.deals} ${b.deals == 1 ? 'deal' : 'deals'}',
  ];
  return '${parts.join(' and ')} ${b.introductions + b.deals == 1 ? 'waits' : 'wait'} for you.';
}

/// Does a text give away an email address or a phone number? The same rule as public._in_tells().
bool tellsContact(String text) {
  final plain = text.replaceAll(
      RegExp(r'\b(\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}|(19|20)\d{2} ?[-/] ?(19|20)\d{2})\b'), ' x ');
  return RegExp(r'[a-z0-9._%+-]+@[a-z0-9-]+\.[a-z]', caseSensitive: false).hasMatch(text) || RegExp(r'\d([ ().-]{0,2}\d){7,}').hasMatch(plain);
}

/// "12500.50" -> "SGD 12,500.50". Works on the text, never on a number.
String moneyText(String amount, String currency) {
  final p = amount.split('.');
  final whole = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '$currency $whole${p.length > 1 ? '.${p[1]}' : ''}';
}

/// What is wrong with a typed amount, or null. The same rule as public._de_amount(), which keeps it exact.
String? amountProblem(String typed, Currency? currency) {
  if (currency == null) return 'Choose a currency from the list.';
  final m = RegExp(r'^([0-9]{1,15}|[0-9]{1,3}(,[0-9]{3}){1,4})(\.([0-9]+))?$').firstMatch(typed.trim());
  if (m == null) return 'Type the amount in numbers, like 12500 or 12,500.00.';
  if ((m[4] ?? '').length > currency.decimals) {
    return currency.decimals == 0
        ? '${currency.code} has no cents. Type a whole number.'
        : 'Type the amount with at most ${currency.decimals} numbers after the point.';
  }
  return RegExp(r'^[0.,]+$').hasMatch(typed.trim()) ? 'The amount must be more than 0.' : null;
}

/// What to mend, by box.
Map<String, String> dealProblems(DealDraft d, List<Currency> currencies, String today, String since) {
  final amount = amountProblem(d.amount, currencies.where((c) => c.code == d.currency).firstOrNull);
  return {
    if (d.what.trim().length < 3) 'what': 'Say what the deal is for.',
    'amount': ?amount,
    if (d.day.isEmpty)
      'day': 'Give the day.'
    else if (d.day.compareTo(today) > 0)
      'day': 'The day can\'t be in the future.'
    else if (since.isNotEmpty && d.day.compareTo(since) < 0)
      'day': 'You were introduced on ${dayText(since)}. Only deals after that go here.',
    if (d.iSold == null) 'seller': 'Say who provides it and gets paid.',
  };
}

String _text(Object? v) => v == null ? '' : '$v'.trim();
Iterable<Map<String, dynamic>> _rows(Object? list) =>
    list is List ? list.whereType<Map>().map((m) => Map<String, dynamic>.from(m)) : const [];

const introductionsOff = 'Introductions and deals aren\'t switched on yet. Please try again later.';

/// Introductions and deal records (database step 020). Staff see all of them, and note commission, on the website.
abstract class IntroductionsApi {
  /// For the menu. Null when it isn't known, also while the database doesn't have introductions.
  Future<Business?> me();

  /// These two throw a [ClubError] when they can't answer.
  Future<IntroductionsHome> home();
  Future<DealsHome> deals();

  /// The member's own phone and email, to start the form from. Empty when it can't be read.
  Future<Contact> ownContact();

  /// Without [one]: for this member themselves, with what they share. The same [key] again is the same request.
  Future<PointsResult> start(Who? one, Who two, String why, Contact? contact, String key);

  /// Answers state met when the other one had said yes. Said again: changes what is shared.
  Future<PointsResult> accept(String id, Contact contact);

  /// A no, taking it back, or no longer sharing.
  Future<PointsResult> close(String id);
  Future<PointsResult> thank(String id, String words);

  /// Without [old]: a new deal, for this introduction.
  Future<PointsResult> saveDeal(Deal? old, String introductionId, DealDraft draft, String key);

  /// decision: confirm, wrong (with a reason) or cancel.
  Future<PointsResult> answerDeal(Deal deal, String decision, [String reason = '']);
}

class SupabaseIntroductionsApi implements IntroductionsApi {
  SupabaseIntroductionsApi(this.client);
  final SupabaseClient client;

  Future<PointsResult> _ask(String fn, [Map<String, dynamic>? params]) async {
    try {
      return PointsResult(Map<String, dynamic>.from(await client.rpc(fn, params: params) as Map));
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202') return PointsResult.failure('server', serverMessage(e.code, notReady: introductionsOff));
      return failedCall(e);
    } catch (e) {
      return failedCall(e);
    }
  }

  Future<Map<String, dynamic>> _read(String fn) async {
    final r = await _ask(fn);
    if (!r.ok) throw ClubError(r.message);
    return r.data;
  }

  @override
  Future<Business?> me() async {
    final r = await _ask('introductions_me');
    int count(Object? v) => (v as num?)?.toInt() ?? 0;
    return r.ok ? (introductions: count(r['introductions']), deals: count(r['deals']), any: r['any'] == true) : null;
  }

  @override
  Future<IntroductionsHome> home() async {
    final r = await _read('introductions_mine');
    return (canStart: r['can_start'] == true, list: _rows(r['list']).map(Introduction.fromJson).toList());
  }

  @override
  Future<DealsHome> deals() async => dealsFromJson(await _read('deals_mine'));

  @override
  Future<Contact> ownContact() async {
    try {
      final r = await client.from('profiles').select('phone, email').eq('id', client.auth.currentUser?.id ?? '').maybeSingle();
      final phone = _text(r?['phone']);
      return Contact(phone: isFullPhone(phone) ? phone : '', email: _text(r?['email']));
    } catch (_) {
      return const Contact();
    }
  }

  @override
  Future<PointsResult> start(Who? one, Who two, String why, Contact? contact, String key) => _ask('introduction_start', {
        'one': one?.toJson() ?? {'me': true},
        'two': two.toJson(),
        'why': why,
        'contact': contact?.toJson(),
        'request_key': key,
      });

  @override
  Future<PointsResult> accept(String id, Contact contact) => _ask('introduction_accept', {'target': id, 'contact': contact.toJson()});

  @override
  Future<PointsResult> close(String id) => _ask('introduction_close', {'target': id, 'reason': null});

  @override
  Future<PointsResult> thank(String id, String words) => _ask('introduction_thank', {'target': id, 'words': words});

  @override
  Future<PointsResult> saveDeal(Deal? old, String introductionId, DealDraft draft, String key) => _ask('deal_save', {
        'target': old?.id,
        'introduction': introductionId,
        'seen_rev': old?.rev,
        'content': {
          'what': draft.what,
          'amount': draft.amount,
          'currency': draft.currency,
          'day': draft.day,
          'seller': draft.iSold == true ? 'me' : 'other',
        },
        'request_key': key,
      });

  @override
  Future<PointsResult> answerDeal(Deal deal, String decision, [String reason = '']) =>
      _ask('deal_answer', {'target': deal.id, 'seen_rev': deal.rev, 'decision': decision, 'reason': reason});
}

DealsHome dealsFromJson(Map<String, dynamic> r) => (
      canRecord: r['can_record'] == true,
      today: _text(r['today']),
      currencies: [
        for (final c in _rows(r['currencies'])) (code: _text(c['code']), label: _text(c['label']), decimals: (c['decimals'] as num?)?.toInt() ?? 0),
      ],
      pairs: [
        for (final p in _rows(r['pairs'])) (introductionId: _text(p['introduction_id']), other: _text(p['other']), since: _text(p['since'])),
      ],
      deals: _rows(r['deals']).map(Deal.fromJson).toList(),
    );

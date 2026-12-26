import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_version.dart';
import 'element.dart';
import 'server_message.dart';
import 'two_step.dart';

/// A problem with a message a member can read. Anything the server said beyond that is dropped.
class ClubError implements Exception {
  const ClubError(this.message);
  final String message;

  @override
  String toString() => message;
}

class NewsPost {
  const NewsPost({required this.title, required this.body, this.pinned = false, this.createdAt, this.updatedAt});

  /// Null when the row has nothing to show.
  static NewsPost? fromRow(Map<String, dynamic> r) {
    final title = _text(r['title']);
    final body = _text(r['body']);
    if (title.isEmpty && body.isEmpty) return null;
    return NewsPost(
      title: title,
      body: body,
      pinned: r['pinned'] == true,
      createdAt: _time(r['created_at']),
      updatedAt: _time(r['updated_at']),
    );
  }

  final String title;
  final String body;
  final bool pinned;
  final DateTime? createdAt;

  /// Set when the title or text was changed after posting.
  final DateTime? updatedAt;
}

/// Pinned posts first, then newest first.
List<NewsPost> sortNews(Iterable<NewsPost> posts) {
  int time(NewsPost p) => p.createdAt?.microsecondsSinceEpoch ?? 0;
  return [...posts]..sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : time(b).compareTo(time(a)));
}

/// A promo code for the elements it lists.
class Offer {
  const Offer({
    required this.id,
    required this.code,
    this.description = '',
    this.discount = '',
    this.elements = const {},
    this.active = true,
  });

  /// Null when the row has no ID or code to redeem.
  static Offer? fromRow(Map<String, dynamic> r) {
    final id = _text(r['id']);
    final code = _text(r['code']);
    if (id.isEmpty || code.isEmpty) return null;
    final list = r['elements'];
    return Offer(
      id: id,
      code: code,
      description: _text(r['description']),
      discount: formatDiscount(r['discount_type'], r['discount_value']),
      // No list means every element, as on the website. An unknown element matches nobody.
      elements: list is List && list.isNotEmpty
          ? list.map(ClubElement.parse).nonNulls.toSet()
          : ClubElement.values.toSet(),
      active: r['is_active'] == true,
    );
  }

  final String id;
  final String code;
  final String description;

  /// "10%" or "$5.00"; empty when unknown.
  final String discount;
  final Set<ClubElement> elements;
  final bool active;

  bool get _forAll => elements.length == ClubElement.values.length;

  /// The database applies the same rule; this keeps codes that are off out of view for people who
  /// manage codes, because the server sends them everything.
  bool isFor(ClubElement? element, {required bool superAdmin}) =>
      active && (superAdmin || _forAll || elements.contains(element));

  String get forText => _forAll
      ? 'For every element'
      : 'For ${[for (final e in ClubElement.values) if (elements.contains(e)) e.label].join(', ')}';
}

String formatDiscount(Object? type, Object? value) {
  final n = num.tryParse('$value');
  if (n == null || !n.isFinite) return '';
  return switch (type) {
    'percentage' => '${n == n.roundToDouble() ? n.round() : n}%',
    'fixed' => '\$${n.toStringAsFixed(2)}',
    _ => '',
  };
}

String _text(Object? v) => v == null ? '' : '$v'.trim();
String? _textOrNull(Object? v) => _text(v).isEmpty ? null : _text(v);
DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

/// The parts of the member's own profile that points_my doesn't have.
typedef MyProfile = ({ClubElement? element, String? displayName, String? cardDesign, bool mustChangePassword, TwoStep? twoStep});

/// Reads the whole row, so a column the database doesn't have yet is just missing.
/// [twoStep] comes from the server's own question, asked for staff only.
MyProfile profileFromRow(Map<String, dynamic>? r, [TwoStep? twoStep]) {
  return (
    element: ClubElement.parse(r?['membership_type']),
    displayName: _textOrNull(r?['display_name']),
    cardDesign: _textOrNull(r?['card_design']),
    mustChangePassword: r?['must_change_password'] == true,
    twoStep: twoStep,
  );
}

/// Whether this member asked for their account to be deleted, and when the club may do it. [on]: asking is possible.
typedef AccountClosing = ({bool on, DateTime? asked, DateTime? from, int points, bool staff});

AccountClosing closingFrom(Object? answer) {
  if (answer is! Map || answer['ok'] != true) {
    final message = answer is Map ? _text(answer['message']) : '';
    throw ClubError(message.isEmpty ? clubMessage(null) : message);
  }
  final asked = _time(answer['asked']), from = _time(answer['from']);
  return (on: answer['on'] == true, asked: from == null ? null : asked, from: from, points: (answer['points'] as num?)?.toInt() ?? 0, staff: answer['staff'] == true);
}

/// News, offers and the member's own profile. Kept apart from PointsApi: nothing here moves points.
/// Every call throws a [ClubError] when it can't answer.
abstract class ClubApi {
  Future<List<NewsPost>> news();
  Future<List<Offer>> offers();

  /// IDs of the offers this member has redeemed.
  Future<Set<String>> myRedemptions();
  Future<void> redeem(String offerId);
  Future<MyProfile> myProfile();

  /// Whether there is a newer app, and where the website is.
  Future<AppNews> appNews();

  /// Asking for the account to be deleted (database step 032).
  Future<AccountClosing> accountClosing();
  Future<AccountClosing> askAccountClosing(String note);
  Future<AccountClosing> stopAccountClosing();

  /// Two-step login: the phone with the codes is lost. A recovery code takes it away.
  Future<void> recoverTwoStep(String code);

  /// Saves the name on the member's own card (empty: back to the registered name). Returns what was saved.
  Future<String?> setDisplayName(String name);

  /// Saves the look of the member's own card. Returns what was saved.
  Future<String?> setCardDesign(String design);
}

class SupabaseClubApi implements ClubApi {
  SupabaseClubApi(this.client);
  final SupabaseClient client;

  String get _uid => client.auth.currentUser?.id ?? (throw const ClubError('Please log in again.'));

  /// [notReady] is said when the function called isn't in the database yet (step not run).
  Future<T> _run<T>(Future<T> Function() call, {String? notReady}) async {
    try {
      return await call();
    } on ClubError {
      rethrow;
    } on PostgrestException catch (e) {
      throw ClubError(clubMessage(e.code, notReady: notReady));
    } catch (_) {
      throw const ClubError(noConnection);
    }
  }

  @override
  Future<List<NewsPost>> news() => _run(() async {
        final rows = await client
            .from('news_posts')
            .select()
            .order('pinned', ascending: false)
            .order('created_at', ascending: false)
            .limit(100);
        return sortNews(rows.map(NewsPost.fromRow).nonNulls);
      });

  @override
  Future<List<Offer>> offers() => _run(() async {
        final rows = await client.from('promo_codes').select().order('created_at', ascending: true);
        return rows.map(Offer.fromRow).nonNulls.toList();
      });

  @override
  Future<Set<String>> myRedemptions() => _run(() async {
        final rows = await client.from('promo_redemptions').select('promo_id').eq('user_id', _uid);
        return {for (final r in rows) '${r['promo_id']}'};
      });

  @override
  Future<void> redeem(String offerId) =>
      _run(() async => client.from('promo_redemptions').insert({'user_id': _uid, 'promo_id': offerId}));

  @override
  Future<MyProfile> myProfile() => _run(() async {
        final row = await client.from('profiles').select().eq('id', _uid).maybeSingle();
        return profileFromRow(row, row?['is_admin'] == true ? await _twoStep() : null);
      });

  /// Null while database step 022 isn't there. Any other failure counts as "couldn't load".
  Future<TwoStep?> _twoStep() async {
    try {
      return TwoStep.parse(await client.rpc('two_step_me'));
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202') return null;
      rethrow;
    }
  }

  /// Before database step 026 the answer is an error, which counts as "nothing new".
  @override
  Future<AppNews> appNews() => _run(() async => AppNews.parse(await client.rpc('app_newest', params: {'platform': platformName, 'build': appBuild})));

  @override
  Future<AccountClosing> accountClosing() => _run(() async => closingFrom(await client.rpc('account_close_me')), notReady: closingOff);
  @override
  Future<AccountClosing> askAccountClosing(String note) => _run(() async => closingFrom(await client.rpc('account_close_ask', params: {'note': note})), notReady: closingOff);
  @override
  Future<AccountClosing> stopAccountClosing() => _run(() async => closingFrom(await client.rpc('account_close_stop')), notReady: closingOff);

  @override
  Future<void> recoverTwoStep(String code) => _run(() async => savedValue(await client.rpc('two_step_recover', params: {'code': code}), 'codes_left'));

  @override
  Future<String?> setDisplayName(String name) =>
      _run(() async => savedValue(await client.rpc('set_display_name', params: {'new_name': name}), 'display_name'),
          notReady: displayNamesOff);

  @override
  Future<String?> setCardDesign(String design) =>
      _run(() async => savedValue(await client.rpc('set_card_design', params: {'new_design': design}), 'card_design'),
          notReady: cardDesignsOff);
}

const closingOff = 'Asking here isn\'t switched on yet.';
const displayNamesOff = 'Display names aren\'t switched on yet. Please try again later.';
const cardDesignsOff = 'Card designs aren\'t switched on yet. Please try again later.';

/// The value the server saved under [key], or its reason for refusing (written for members, like the points answers).
String? savedValue(Object? answer, String key) {
  if (answer is! Map || answer['ok'] != true) {
    final message = answer is Map ? _text(answer['message']) : '';
    throw ClubError(message.isEmpty ? clubMessage(null) : message);
  }
  return _textOrNull(answer[key]);
}

/// [serverMessage], plus the one error only offers can give.
String clubMessage(String? code, {String? notReady}) =>
    code == '23505' ? 'You have already redeemed this offer.' : serverMessage(code, notReady: notReady);

import 'package:supabase_flutter/supabase_flutter.dart';

import 'club_api.dart';
import 'format.dart';
import 'points_api.dart';
import 'server_message.dart';

/// Something a member can swap points for. [partner] is empty for a reward from the club itself.
class Reward {
  const Reward({
    required this.id,
    this.rev = 1,
    required this.title,
    this.about = '',
    this.howToUse = '',
    required this.points,
    this.partner = '',
    this.partnerAbout = '',
    this.left,
    this.perMember,
    this.mineLeft,
    this.useBy = '',
  });

  factory Reward.fromJson(Map<String, dynamic> r) => Reward(
        id: _text(r['id']),
        rev: _int(r['rev']) ?? 0,
        title: _text(r['title']),
        about: _text(r['about']),
        howToUse: _text(r['how_to_use']),
        points: _int(r['points']) ?? 0,
        partner: _text(r['partner']),
        partnerAbout: _text(r['partner_about']),
        left: _int(r['left']),
        perMember: _int(r['per_member']),
        mineLeft: _int(r['mine_left']),
        useBy: _text(r['use_by']),
      );

  final String id;

  /// Goes up with every change, so nobody pays a price they didn't see.
  final int rev;
  final String title;
  final String about;
  final String howToUse;
  final int points;
  final String partner;
  final String partnerAbout;

  /// Null: no limit.
  final int? left;
  final int? perMember;
  final int? mineLeft;

  /// The last day to use it when it is swapped today.
  final String useBy;

  /// Why it can't be swapped for now, or null. In the words of the website (whyNotSwap in src/domain/rewards.ts).
  String? whyNot(num balance) {
    if (left == 0) return 'None left';
    if (mineLeft == 0) return perMember == 1 ? 'You\'ve had this one' : 'You\'ve had the most for each member';
    if (balance < points) return 'You need ${formatPoints(points - balance)} more points';
    return null;
  }
}

/// ended: its last day has passed.
enum ClaimState {
  open('Ready to use'),
  used('Used'),
  cancelled('Cancelled, points returned'),
  ended('Ended');

  const ClaimState(this.label);
  final String label;
}

/// One swap, in the words of that moment.
class Claim {
  const Claim({
    required this.id,
    required this.code,
    required this.title,
    this.about = '',
    this.howToUse = '',
    this.partner = '',
    this.partnerAbout = '',
    this.points = 0,
    this.state = ClaimState.open,
    this.useBy = '',
    this.usedAt,
    this.note = '',
    this.ownCancel = false,
    this.useNow = false,
    this.who = '',
    this.whyNot = '',
  });

  factory Claim.fromJson(Map<String, dynamic> r) => Claim(
        id: _text(r['id']),
        code: _text(r['code']),
        title: _text(r['title']),
        about: _text(r['about']),
        howToUse: _text(r['how_to_use']),
        partner: _text(r['partner']),
        partnerAbout: _text(r['partner_about']),
        points: _int(r['points']) ?? 0,
        // A state this version doesn't know is not shown as one that can be used.
        state: ClaimState.values.asNameMap()[r['state']] ?? ClaimState.ended,
        useBy: _text(r['use_by']),
        usedAt: DateTime.tryParse(_text(r['used_at']))?.toLocal(),
        note: _text(r['note']),
        ownCancel: r['own_cancel'] == true,
        useNow: r['use_now'] == true,
        who: _text(r['who']),
        whyNot: _text(r['why_not']),
      );

  final String id;
  final String code;
  final String title;
  final String about;
  final String howToUse;
  final String partner;
  final String partnerAbout;
  final int points;
  final ClaimState state;
  final String useBy;
  final DateTime? usedAt;

  /// Why staff cancelled it.
  final String note;

  /// The member may cancel it: a club reward that can still be used.
  final bool ownCancel;

  /// The member marks it as used in front of the partner.
  final bool useNow;

  /// At the counter: whose it is (staff only), and why it can't be confirmed.
  final String who;
  final String whyNot;

  String get from => partner.isEmpty ? 'From the club' : partner;

  /// Easier to read out: "ABCD-EFGH".
  String get shownCode => code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;
}

/// Everything on the Use points page.
class RewardsHome {
  const RewardsHome({
    this.club = false,
    this.partners = false,
    this.balance = 0,
    this.rewards = const [],
    this.mine = const [],
  });

  factory RewardsHome.fromJson(Map<String, dynamic> r) => RewardsHome(
        club: r['club'] == true,
        partners: r['partners'] == true,
        balance: _int(r['balance']) ?? 0,
        rewards: _rows(r['rewards']).map(Reward.fromJson).toList(),
        mine: _rows(r['mine']).map(Claim.fromJson).toList(),
      );

  /// The club's two switches.
  final bool club;
  final bool partners;
  final int balance;
  final List<Reward> rewards;
  final List<Claim> mine;
}

/// How many the member can still use, and whether they confirm other people's codes.
typedef MyRewards = ({int open, bool counter});

String _text(Object? v) => v == null ? '' : '$v'.trim();
int? _int(Object? v) => (v as num?)?.toInt();
Iterable<Map<String, dynamic>> _rows(Object? list) =>
    list is List ? list.whereType<Map>().map((m) => Map<String, dynamic>.from(m)) : const [];

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "2027-01-25" -> "25 Jan 2027". A day, not a moment, so no time zone can shift it.
String dayText(String day) {
  final p = day.split('-').map(int.tryParse).toList();
  return p.length != 3 || p.contains(null) || p[1]! < 1 || p[1]! > 12 ? day : '${p[2]} ${_months[p[1]! - 1]} ${p[0]}';
}

const rewardsOff = 'Rewards aren\'t switched on yet. Please try again later.';

/// Club rewards and partner offers (database step 019). Staff set them up, and cancel other people's, on the website.
abstract class RewardsApi {
  /// Throws a [ClubError] when it can't answer.
  Future<RewardsHome> home();

  /// For the menu. Null when it isn't known, also while the database doesn't have rewards.
  Future<MyRewards?> me();

  /// The same [key] again gives the same answer, so a lost one never costs points twice. The answer has the claim.
  Future<PointsResult> swap(String id, int rev, String pin, String key);
  Future<PointsResult> useNow(String id);

  /// The member's own club reward. Gives the points back.
  Future<PointsResult> cancel(String id);

  /// What a member's code is. Changes nothing.
  Future<PointsResult> look(String code);
  Future<PointsResult> confirm(String code);
}

/// The claim in an answer to [RewardsApi.swap] and the calls after it.
Claim claimOf(PointsResult r) => Claim.fromJson(Map<String, dynamic>.from(r['claim'] as Map));

class SupabaseRewardsApi implements RewardsApi {
  SupabaseRewardsApi(this.client);
  final SupabaseClient client;

  Future<PointsResult> _ask(String fn, [Map<String, dynamic>? params]) async {
    try {
      return PointsResult(Map<String, dynamic>.from(await client.rpc(fn, params: params) as Map));
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202') return PointsResult.failure('server', serverMessage(e.code, notReady: rewardsOff));
      return failedCall(e);
    } catch (e) {
      return failedCall(e);
    }
  }

  @override
  Future<RewardsHome> home() async {
    final r = await _ask('rewards_list');
    if (!r.ok) throw ClubError(r.message);
    return RewardsHome.fromJson(r.data);
  }

  @override
  Future<MyRewards?> me() async {
    final r = await _ask('rewards_me');
    return r.ok ? (open: _int(r['open']) ?? 0, counter: r['counter'] != null) : null;
  }

  @override
  Future<PointsResult> swap(String id, int rev, String pin, String key) =>
      _ask('reward_swap', {'target': id, 'seen_rev': rev, 'pin': pin, 'idem_key': key});

  @override
  Future<PointsResult> useNow(String id) => _ask('reward_use_now', {'target': id});

  @override
  Future<PointsResult> cancel(String id) => _ask('reward_cancel', {'target': id, 'reason': null});

  @override
  Future<PointsResult> look(String code) => _ask('reward_code_look', {'code': code});

  @override
  Future<PointsResult> confirm(String code) => _ask('reward_code_use', {'code': code});
}

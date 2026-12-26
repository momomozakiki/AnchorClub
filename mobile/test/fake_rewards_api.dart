import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/rewards_api.dart';

const umbrella = Reward(
    id: 'r1', title: 'Club umbrella', about: 'Blue.', howToUse: 'Collect it at the office.', points: 800, left: 3, perMember: 1, mineLeft: 1, useBy: '2027-01-25');
const coffee = Reward(id: 'r2', rev: 4, title: 'One free coffee', points: 300, partner: 'Harbour Coffee', partnerAbout: '12 Example Road', useBy: '2027-01-25');

/// A small in-memory stand-in. The rules themselves are tested on the database.
class FakeRewardsApi implements RewardsApi {
  final calls = <String>[];
  final keys = <String>[];
  bool club = true;
  bool partners = true;
  bool counter = false;
  int balance = 1000;
  List<Reward> rewards = [umbrella, coffee];
  List<Map<String, dynamic>> claims = [];

  /// The database doesn't have rewards yet.
  bool missing = false;

  /// The server does the next action, but its answer never arrives.
  bool loseNextReply = false;
  final _done = <String, Map<String, dynamic>>{};

  PointsResult _err(String e, String m) => PointsResult.failure(e, m);

  PointsResult _answer(Map<String, dynamic> claim) {
    if (loseNextReply) {
      loseNextReply = false;
      return _err('network', 'Couldn\'t reach AnchorClub. Check your connection and try again.');
    }
    return PointsResult({'ok': true, 'balance': balance, 'claim': claim});
  }

  Map<String, dynamic>? _open(String key, String value) =>
      claims.where((c) => c[key] == value && c['state'] == 'open').firstOrNull;

  void _set(Map<String, dynamic> c, String state) => c.addAll({'state': state, 'own_cancel': false, 'use_now': false});

  @override
  Future<RewardsHome> home() async {
    calls.add('home');
    if (missing) throw const ClubError(rewardsOff);
    return RewardsHome(
        club: club,
        partners: partners,
        balance: balance,
        rewards: [for (final r in rewards) if (r.partner.isEmpty ? club : partners) r],
        mine: claims.map(Claim.fromJson).toList());
  }

  @override
  Future<MyRewards?> me() async =>
      missing ? null : (open: claims.where((c) => c['state'] == 'open').length, counter: counter);

  @override
  Future<PointsResult> swap(String id, int rev, String pin, String key) async {
    calls.add('swap:$id:$rev');
    keys.add(key);
    if (_done[key] != null) return _answer(_done[key]!);
    if (pin != '135790') return _err('wrong_pin', 'Wrong PIN. 4 tries left.');
    final r = rewards.firstWhere((r) => r.id == id);
    if (r.rev != rev) return _err('changed', 'This changed while you were looking. Check it again first.');
    balance -= r.points;
    final club = r.partner.isEmpty;
    final claim = <String, dynamic>{
      'id': 'k${claims.length + 1}', 'code': 'ABCDEFG${claims.length + 2}', 'title': r.title, 'points': r.points, 'state': 'open',
      'use_by': r.useBy, 'own_cancel': club, 'use_now': !club, if (!club) 'partner': r.partner, 'how_to_use': r.howToUse,
    };
    claims.add(claim);
    _done[key] = claim;
    return _answer(claim);
  }

  @override
  Future<PointsResult> useNow(String id) async {
    calls.add('useNow:$id');
    final c = _open('id', id);
    if (c == null) return _err('used', 'Already used.');
    _set(c, 'used');
    return _answer(c);
  }

  @override
  Future<PointsResult> cancel(String id) async {
    calls.add('cancel:$id');
    final c = _open('id', id);
    if (c == null) return _err('used', 'Already used.');
    _set(c, 'cancelled');
    balance += c['points'] as int;
    return _answer(c);
  }

  @override
  Future<PointsResult> look(String code) async {
    calls.add('look:$code');
    final c = claims.where((c) => c['code'] == code.replaceAll('-', '').toUpperCase()).firstOrNull;
    if (c == null) return _err('not_found', 'No reward has this code. Check the 8 characters.');
    return PointsResult({
      'ok': true,
      'claim': {...c, 'who': 'Bob (Earth Card ID No. 00000002)', if (c['state'] == 'used') 'why_not': 'Already used on 26 Dec 2026, 14:00.'},
    });
  }

  @override
  Future<PointsResult> confirm(String code) async {
    calls.add('confirm:$code');
    final c = _open('code', code);
    if (c == null) return _err('used', 'Already used on 26 Dec 2026, 14:00.');
    _set(c, 'used');
    return _answer(c);
  }
}

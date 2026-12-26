import 'package:supabase_flutter/supabase_flutter.dart';

import 'server_message.dart';

/// The answer to every points call. The server decides everything; the app
/// only shows [message] when [ok] is false.
class PointsResult {
  PointsResult(this.data);

  factory PointsResult.failure(String error, String message) =>
      PointsResult({'ok': false, 'error': error, 'message': message});

  final Map<String, dynamic> data;

  bool get ok => data['ok'] == true;
  String? get error => data['error'] as String?;
  String get message => (data['message'] as String?) ?? 'Something went wrong. Please try again.';
  dynamic operator [](String key) => data[key];
}

/// What the signed-in person may do, from points_my (database step 014, Settings > Permissions on the
/// website). The server checks every action again; this only hides what they can't use.
/// Before step 014 the server sends no list: admins then get the admin defaults, members the member ones.
class Perms {
  const Perms(this._keys, {this.admin = false, this.superAdmin = false});

  factory Perms.of(PointsResult me) {
    final list = me['permissions'];
    return Perms(list is List ? list.map((e) => '$e').toSet() : null,
        admin: me['is_admin'] == true, superAdmin: me['is_super_admin'] == true);
  }

  final Set<String>? _keys;
  final bool admin;
  final bool superAdmin;

  static const _adminNever = {'points.create', 'points.limits', 'settings.membership_points', 'permissions.manage', 'members.admin'};
  static const _member = {'points.send', 'news.read', 'offers.use'};

  bool can(String key) {
    final keys = _keys;
    if (keys != null) return keys.contains(key);
    if (superAdmin) return key != 'points.request_stock';
    if (admin) return !_adminNever.contains(key);
    return _member.contains(key);
  }
}

/// A reason for giving points, from the club's list (website: Settings).
class PointReason {
  const PointReason(this.label, {this.usualPoints});
  final String label;

  /// Filled in when the reason is chosen. Null: none.
  final int? usualPoints;
}

class LedgerEntry {
  LedgerEntry({
    required this.createdAt,
    required this.amount,
    required this.balanceAfter,
    required this.kind,
    this.counterparty,
    this.note,
    this.account = 'points',
  });

  factory LedgerEntry.fromRow(Map<String, dynamic> r) => LedgerEntry(
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
        amount: (r['amount'] as num).toInt(),
        balanceAfter: (r['balance_after'] as num).toInt(),
        kind: r['kind'] as String,
        counterparty: r['counterparty_label'] as String?,
        note: r['note'] as String?,
        account: (r['account'] as String?) ?? 'points',
      );

  final DateTime createdAt;
  final int amount;
  final int balanceAfter;
  final String kind;
  final String? counterparty;
  final String? note;

  /// 'points' (my own balance) or 'stock' (an admin's top-up stock).
  final String account;
  bool get isStock => account == 'stock';

  String get title => switch (kind) {
        'admin_issue' => counterparty == null ? 'Added by the club' : 'Top-up from ${counterparty!}',
        'admin_remove' => 'Removed by the club',
        'transfer_out' => 'Paid ${counterparty ?? ''}',
        'transfer_in' => 'Received from ${counterparty ?? ''}',
        'gift_hold' => 'Held in a Send code',
        'gift_claim' => 'Collected from ${counterparty ?? ''}',
        'gift_refund' => 'Send code returned',
        'topup_in' => 'Top-up from ${counterparty ?? ''}',
        'type_issue' => 'Membership points',
        'type_in' => 'Membership points from ${counterparty ?? ''}',
        'topup_reverse' => 'Top-up taken back by ${counterparty ?? ''}',
        'stock_issue' => 'Top-up stock from ${counterparty ?? ''}',
        'stock_remove' => 'Top-up stock taken back by ${counterparty ?? ''}',
        'topup_out' => 'Topped up ${counterparty ?? ''}',
        'topup_return' => 'Top-up taken back from ${counterparty ?? ''}',
        'reward_spend' => 'Swapped for a reward',
        'reward_return' => 'Points back for a cancelled reward',
        _ => kind,
      };
}

class AdminAccount {
  AdminAccount(this.row);
  final Map<String, dynamic> row;
  String get memberId => row['member_id'] as String;
  String get name => row['name'] as String;
  String get email => row['email'] as String;
  int get memberNo => (row['member_no'] as num).toInt();
  String get status => row['status'] as String;
  int get balance => (row['balance'] as num).toInt();
  bool get frozen => row['frozen'] as bool;
  bool get pinSet => row['pin_set'] as bool;
  int get stock => (row['stock'] as num?)?.toInt() ?? 0;
  bool get isAdmin => row['is_admin'] == true;
  bool get isSuperAdmin => row['is_super_admin'] == true;
}

/// Everything the app asks the server. Screens only talk to this, so tests
/// can swap in a fake.
abstract class PointsApi {
  Future<PointsResult> my();
  Future<PointsResult> setPin(String password, String newPin);
  Future<PointsResult> createRequest(int amount, String? note, String key);
  Future<PointsResult> createGift(int amount, String? note, int? forMemberNo, String pin, String key);
  Future<PointsResult> preview(String qr);
  Future<PointsResult> pay(String qr, String pin, String key);
  Future<PointsResult> claim(String qr, String key);
  Future<PointsResult> cancel(String codeId);
  /// Admins: a code the Super Admin scans to give top-up stock.
  Future<PointsResult> createStockRequest(int amount, String? note, String key);
  /// Admins and the Super Admin: top up a scanned code (from stock, or new points for the Super Admin).
  /// [reason] is one from [reasons], or null for a stock request and while the club has no list.
  Future<PointsResult> topupPay(String qr, String pin, String key, {String? reason});

  /// The reasons for giving points. Null while the database has no list: then any words will do. Throws when it can't answer.
  Future<List<PointReason>?> reasons();
  Future<String?> codeStatus(String codeId);
  Future<List<LedgerEntry>> history();

  Future<List<AdminAccount>> adminAccounts();
  Future<PointsResult> adminAdjust(String memberId, int amount, String reason, String pin, String key);
  /// Super Admin only: give (positive) or take back (negative) an admin's top-up stock.
  Future<PointsResult> saStock(String memberId, int amount, String reason, String pin, String key);
  Future<PointsResult> adminFreeze(String memberId, bool freeze, String? reason);
  Future<PointsResult> adminClearPin(String memberId);
  Future<Map<String, dynamic>> settings();
  Future<PointsResult> adminSetSettings(Map<String, dynamic> changes);
  Future<PointsResult> adminAudit();
  Future<PointsResult> adminSweep();
}

/// The answer when a call threw instead of answering. The database's own words are never shown.
PointsResult failedCall(Object e) {
  // A bare web status (2xx or 5xx) is from something between us and the database, such as a gateway that
  // stopped waiting. The points may have moved, so it counts as a lost connection, not as an answer.
  if (e is! PostgrestException || RegExp(r'^[25]\d\d$').hasMatch(e.code ?? '')) {
    return PointsResult.failure('network', noConnection);
  }
  return PointsResult.failure('server', serverMessage(e.code));
}

class SupabasePointsApi implements PointsApi {
  SupabasePointsApi(this.client);
  final SupabaseClient client;

  Future<PointsResult> _rpc(String fn, [Map<String, dynamic>? params]) async {
    try {
      final r = await client.rpc(fn, params: params);
      return PointsResult(Map<String, dynamic>.from(r as Map));
    } catch (e) {
      return failedCall(e);
    }
  }

  @override
  Future<PointsResult> my() => _rpc('points_my');

  @override
  Future<PointsResult> setPin(String password, String newPin) =>
      _rpc('points_set_pin', {'password': password, 'new_pin': newPin});

  @override
  Future<PointsResult> createRequest(int amount, String? note, String key) =>
      _rpc('points_create_request', {'amount': amount, 'note': note, 'idem_key': key});

  @override
  Future<PointsResult> createGift(int amount, String? note, int? forMemberNo, String pin, String key) =>
      _rpc('points_create_gift', {
        'amount': amount,
        'note': note,
        'for_member_no': forMemberNo,
        'pin': pin,
        'idem_key': key,
      });

  @override
  Future<PointsResult> preview(String qr) => _rpc('points_preview', {'code': qr});

  @override
  Future<PointsResult> pay(String qr, String pin, String key) =>
      _rpc('points_pay', {'code': qr, 'pin': pin, 'idem_key': key});

  @override
  Future<PointsResult> claim(String qr, String key) => _rpc('points_claim', {'code': qr, 'idem_key': key});

  @override
  Future<PointsResult> cancel(String codeId) => _rpc('points_cancel', {'code_id': codeId});

  @override
  Future<PointsResult> createStockRequest(int amount, String? note, String key) =>
      _rpc('points_create_stock_request', {'amount': amount, 'note': note, 'idem_key': key});

  @override
  Future<PointsResult> topupPay(String qr, String pin, String key, {String? reason}) =>
      // Left out when there is none, for a database that doesn't know it yet.
      _rpc('points_topup_pay', {'code': qr, 'pin': pin, 'idem_key': key, 'reason': ?reason});

  @override
  Future<List<PointReason>?> reasons() async {
    final Object? r;
    try {
      r = await client.rpc('point_reasons_list');
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202') return null;
      rethrow;
    }
    if (r is! Map || r['ok'] != true) return const [];
    return [
      for (final x in (r['reasons'] as List).cast<Map>())
        if (x['on'] == true) PointReason('${x['label']}', usualPoints: (x['usual_points'] as num?)?.toInt()),
    ];
  }

  @override
  Future<String?> codeStatus(String codeId) async {
    try {
      final r = await client.from('point_codes').select('status').eq('id', codeId).maybeSingle();
      return r?['status'] as String?;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<LedgerEntry>> history() async {
    final uid = client.auth.currentUser?.id;
    if (uid == null) return [];
    final rows = await client
        .from('point_ledger')
        .select('created_at, amount, balance_after, kind, counterparty_label, note, account')
        .eq('member_id', uid)
        .order('created_at', ascending: false)
        .limit(100);
    return [for (final r in rows) LedgerEntry.fromRow(r)];
  }

  @override
  Future<List<AdminAccount>> adminAccounts() async {
    final rows = await client.rpc('points_admin_accounts') as List;
    return [for (final r in rows) AdminAccount(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<PointsResult> adminAdjust(String memberId, int amount, String reason, String pin, String key) =>
      _rpc('points_admin_adjust',
          {'target': memberId, 'amount': amount, 'reason': reason, 'pin': pin, 'idem_key': key});

  @override
  Future<PointsResult> saStock(String memberId, int amount, String reason, String pin, String key) =>
      _rpc('points_sa_stock', {'target': memberId, 'amount': amount, 'reason': reason, 'pin': pin, 'idem_key': key});

  @override
  Future<PointsResult> adminFreeze(String memberId, bool freeze, String? reason) =>
      _rpc('points_admin_freeze', {'target': memberId, 'do_freeze': freeze, 'reason': reason});

  @override
  Future<PointsResult> adminClearPin(String memberId) => _rpc('points_admin_clear_pin', {'target': memberId});

  @override
  Future<Map<String, dynamic>> settings() async {
    final r = await client.from('point_settings').select().single();
    return Map<String, dynamic>.from(r);
  }

  @override
  Future<PointsResult> adminSetSettings(Map<String, dynamic> changes) =>
      _rpc('points_admin_set_settings', {'changes': changes});

  @override
  Future<PointsResult> adminAudit() => _rpc('points_admin_audit');

  @override
  Future<PointsResult> adminSweep() => _rpc('points_admin_sweep');
}

import 'dart:async';

import 'package:anchorclub_mobile/src/points_api.dart';

/// A small in-memory stand-in for the server, enough to drive the screens.
class FakePointsApi implements PointsApi {
  int balance = 1000;
  bool pinSet = true;
  bool isAdmin = false;
  bool isSuperAdmin = false;
  int stock = 0;
  bool frozen = false;
  bool approved = true;
  bool transfersOn = true;
  int maxPerTransfer = 5000000;

  /// Null: a server from before step 014, which sends no list.
  List<String>? permissions;
  bool offline = false;

  List<LedgerEntry> rows = [
    LedgerEntry(
      createdAt: DateTime(2026, 12, 18, 9, 30),
      amount: -200,
      balanceAfter: 800,
      kind: 'transfer_out',
      counterparty: 'Bob (Earth Card ID No. 00000002)',
      note: 'Lunch',
    ),
  ];
  String pin = '135790';
  final calls = <String>[];
  final keys = <String>[];
  final codes = <String, Map<String, dynamic>>{};
  Map<String, dynamic>? scanned; // what preview() answers
  bool dropNextCreate = false;

  /// The server does the next points action, but its answer never arrives.
  bool loseNextReply = false;

  /// Holds pay(), making codes and adminAdjust() open until completed.
  Completer<void>? gate;

  /// What the next points action and my() answer instead, without doing anything.
  PointsResult? refuseNext;
  PointsResult? myAnswer;

  bool historyDown = false;
  bool adminDown = false;
  bool statusDown = false;
  PointsResult? cancelAnswer;

  /// Codes past their time on the server's clock. As in the database, their row says "open" until my() closes them.
  final pastTime = <String>{};

  static const lost = 'Couldn\'t reach AnchorClub. Check your connection and try again.';
  final _ops = <String, (String, PointsResult)>{};

  /// One-time keys, as _pt_idem_begin does them: the PIN is not part of the request.
  Future<PointsResult> _once(String key, String request, PointsResult Function() act) async {
    keys.add(key);
    await gate?.future;
    final refusal = refuseNext;
    refuseNext = null;
    if (refusal != null) return refusal;
    final earlier = _ops[key];
    if (earlier != null && earlier.$1 != request) {
      return _err('key_reused', 'This request key was already used for something else.');
    }
    final res = earlier?.$2 ?? act();
    _ops[key] = (request, res);
    if (loseNextReply) {
      loseNextReply = false;
      return _err('network', lost);
    }
    return res;
  }

  PointsResult _err(String e, String m) => PointsResult.failure(e, m);

  @override
  Future<PointsResult> my() async {
    if (offline) return _err('network', 'No connection.');
    if (myAnswer != null) return myAnswer!;
    for (final id in pastTime) {
      if (codes[id]?['status'] == 'open') codes[id]!['status'] = 'expired';
    }
    return PointsResult({
        'ok': true,
        'balance': balance,
        'frozen': frozen,
        'can_use': approved && !frozen,
        'member_no': 7,
        'name': 'Alice',
        'is_admin': isAdmin,
        'is_super_admin': isSuperAdmin,
        'stock': stock,
        'pin_set': pinSet,
        'transfers_enabled': transfersOn,
        'max_per_transfer': maxPerTransfer,
        'permissions': ?permissions,
        'daily_send_limit': 10000000,
        'sent_24h': 0,
      });
  }

  @override
  Future<PointsResult> setPin(String password, String newPin) async {
    calls.add('setPin');
    if (password != 'secret') return _err('bad_password', 'Your login password is not correct.');
    pin = newPin;
    pinSet = true;
    return PointsResult({'ok': true});
  }

  Future<PointsResult> _create(String kind, int amount, String key) async {
    keys.add(key);
    await gate?.future;
    final id = 'code-${codes.length + 1}';
    codes[id] = {'status': 'open', 'kind': kind, 'amount': amount};
    final res = {
      'ok': true,
      'code_id': id,
      'qr': 'ACPT1.${'A' * 31}${codes.length}',
      'amount': amount,
      'expires_at': DateTime.now().add(const Duration(minutes: 10)).toUtc().toIso8601String(),
    };
    if (dropNextCreate) {
      dropNextCreate = false;
      return PointsResult(Map.of(res)..remove('qr'));
    }
    return PointsResult(res);
  }

  @override
  Future<PointsResult> createRequest(int amount, String? note, String key) async {
    calls.add('createRequest');
    return _create('request', amount, key);
  }

  @override
  Future<PointsResult> createGift(int amount, String? note, int? forMemberNo, String pin, String key) async {
    calls.add('createGift');
    keys.add(key);
    if (pin != this.pin) return _err('wrong_pin', 'Wrong PIN. 4 tries left.');
    if (amount > balance) return _err('not_enough', 'You don\'t have enough points.');
    keys.removeLast();
    balance -= amount;
    return _create('gift', amount, key);
  }

  @override
  Future<PointsResult> createStockRequest(int amount, String? note, String key) async {
    calls.add('createStockRequest');
    return _create('stock_request', amount, key);
  }

  @override
  Future<PointsResult> topupPay(String qr, String pin, String key, {String? reason}) async {
    calls.add(reason == null ? 'topupPay' : 'topupPay:$reason');
    keys.add(key);
    if (pin != this.pin) return _err('wrong_pin', 'Wrong PIN. 4 tries left.');
    final amount = scanned!['amount'] as int;
    if (!isSuperAdmin) {
      if (amount > stock) return _err('not_enough_stock', 'Your top-up stock is $stock points.');
      stock -= amount;
    }
    return PointsResult({'ok': true, 'amount': amount, 'created': isSuperAdmin, 'stock': stock});
  }

  /// Null: a server from before step 019, which has no list.
  List<PointReason>? reasonList;
  bool reasonsDown = false;

  @override
  Future<List<PointReason>?> reasons() async => reasonsDown ? throw Exception('offline') : reasonList;

  @override
  Future<PointsResult> preview(String qr) async {
    calls.add('preview');
    return PointsResult(scanned ?? {'ok': false, 'error': 'not_found', 'message': 'Not a code.'});
  }

  @override
  Future<PointsResult> pay(String qr, String pin, String key) async {
    calls.add('pay');
    return _once(key, 'pay:$qr', () {
      if (pin != this.pin) return _err('wrong_pin', 'Wrong PIN. 4 tries left.');
      final amount = scanned!['amount'] as int;
      balance -= amount;
      return PointsResult({'ok': true, 'amount': amount, 'balance': balance});
    });
  }

  @override
  Future<PointsResult> claim(String qr, String key) async {
    calls.add('claim');
    keys.add(key);
    final amount = scanned!['amount'] as int;
    balance += amount;
    return PointsResult({'ok': true, 'amount': amount, 'balance': balance});
  }

  @override
  Future<PointsResult> cancel(String codeId) async {
    calls.add('cancel:$codeId');
    if (cancelAnswer != null) return cancelAnswer!;
    codes[codeId]?['status'] = 'cancelled';
    return PointsResult({'ok': true});
  }

  @override
  Future<String?> codeStatus(String codeId) async => statusDown ? null : codes[codeId]?['status'] as String?;

  @override
  Future<List<LedgerEntry>> history() async {
    if (offline || historyDown) throw Exception('offline');
    return rows;
  }

  @override
  Future<List<AdminAccount>> adminAccounts() async {
    if (adminDown) throw Exception('offline');
    return [
        AdminAccount({
          'member_id': 'u1',
          'name': 'Alice',
          'email': 'alice@example.com',
          'member_no': 7,
          'status': 'approved',
          'balance': balance,
          'frozen': false,
          'pin_set': true,
        }),
      ];
  }

  @override
  Future<PointsResult> adminAdjust(String memberId, int amount, String reason, String pin, String key) async {
    calls.add('adjust:$amount:$reason');
    return _once(key, 'adjust:$memberId:$amount:$reason', () {
      if (pin != this.pin) return _err('wrong_pin', 'Wrong PIN. 4 tries left.');
      balance += amount;
      return PointsResult({'ok': true});
    });
  }

  @override
  Future<PointsResult> saStock(String memberId, int amount, String reason, String pin, String key) async {
    calls.add('stock:$amount:$reason');
    return PointsResult({'ok': true, 'stock': amount});
  }

  @override
  Future<PointsResult> adminFreeze(String memberId, bool freeze, String? reason) async =>
      PointsResult({'ok': true});

  @override
  Future<PointsResult> adminClearPin(String memberId) async => PointsResult({'ok': true});

  final settingsMap = <String, dynamic>{
    'transfers_enabled': true,
    'max_per_transfer': 5000000,
    'daily_send_limit': 10000000,
    'request_minutes': 10,
    'gift_minutes': 30,
    'max_open_codes': 5,
    'actions_per_minute': 20,
    'pin_max_tries': 5,
    'pin_lock_minutes': 15,
  };

  @override
  Future<Map<String, dynamic>> settings() async => Map.of(settingsMap);

  @override
  Future<PointsResult> adminSetSettings(Map<String, dynamic> changes) async {
    calls.add('settings:$changes');
    settingsMap.addAll(changes);
    return PointsResult({'ok': true});
  }

  @override
  Future<PointsResult> adminAudit() async => PointsResult({
        'ok': true,
        'balanced': true,
        'issued': balance,
        'balances': balance,
        'held_in_codes': 0,
        'mismatched_members': <dynamic>[],
      });

  @override
  Future<PointsResult> adminSweep() async => PointsResult({'ok': true, 'expired': 0});
}

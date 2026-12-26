import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';
import '../widgets.dart';
import 'admin_dialogs.dart';

/// Admin tools. The server checks admin rights on every call; this screen
/// only collects input and shows the answers.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, this.superAdmin = false, this.perms, this.keys});

  /// A Super Admin also gives and takes back admins' top-up stock.
  final bool superAdmin;

  /// What this person may do (Settings > Permissions on the website). Null: the defaults for their role.
  final Perms? perms;

  /// Where the one-time keys for points and stock are kept. Null: only as long as this screen.
  final RequestKeys? keys;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  bool _can(String key) => (widget.perms ?? Perms(null, admin: true, superAdmin: widget.superAdmin)).can(key);

  List<AdminAccount>? _accounts;
  Map<String, dynamic>? _settings;
  PointsResult? _audit;

  /// Null: the club has no list, so any words will do.
  List<PointReason>? _reasons;
  String? _error;

  late final _keys = widget.keys ?? RequestKeys();

  /// A member action is on its way. No second one can start meanwhile.
  bool _busy = false;

  int _run = 0;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_accounts == null && _error == null) _load();
  }

  Future<void> _load() async {
    final api = AppScope.apiOf(context);
    final run = ++_run;
    _loading = true;
    try {
      final accounts = await api.adminAccounts();
      final settings = await api.settings();
      final audit = _can('points.audit')
          ? await api.adminAudit()
          : PointsResult.failure('not_admin', 'You don\'t have permission to run the points check.');
      final reasons = widget.superAdmin || _can('points.topup') ? await api.reasons() : null;
      // An older, slower answer must not replace newer balances.
      if (!mounted || run != _run) return;
      setState(() {
        _loading = false;
        _accounts = accounts;
        _settings = settings;
        _audit = audit;
        _reasons = reasons;
        _error = null;
      });
    } catch (_) {
      if (!mounted || run != _run) return;
      setState(() {
        _loading = false;
        _error = 'Couldn\'t load the admin data.';
      });
    }
  }

  void _reload() {
    _load();
    setState(() {}); // shows that it is loading
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin: points'),
          bottom: const TabBar(tabs: [Tab(text: 'Members'), Tab(text: 'Settings'), Tab(text: 'Check')]),
        ),
        body: LoadView(
          ready: _accounts != null,
          problem: _error,
          onRetry: () {
            setState(() => _error = null);
            _load();
          },
          builder: (_) => Column(children: [
            SizedBox(height: 4, child: _busy || _loading ? const LinearProgressIndicator() : null),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: NoticeCard('These figures may be old. $_error',
                    icon: Icons.cloud_off_outlined, action: 'Try again', onAction: _loading ? null : _reload),
              ),
            Expanded(child: TabBarView(children: [_members(), _settingsTab(), _check()])),
          ]),
        ),
      ),
    );
  }

  Widget _members() {
    final list = _accounts!;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        itemCount: list.length,
        itemBuilder: (_, i) => _memberCard(list[i]),
      ),
    );
  }

  Widget _memberCard(AdminAccount a) => SoftCard(
        padding: EdgeInsets.zero,
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          title: Text('${a.name} (${formatMemberNo(a.memberNo)})', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text([
            a.email,
            a.status,
            if (a.isSuperAdmin) 'Super Admin',
            if (a.isAdmin && !a.isSuperAdmin) 'stock ${formatPoints(a.stock)}',
            if (a.frozen) 'on hold',
            if (!a.pinSet) 'no PIN',
          ].join(' · ')),
          trailing: Text(formatPoints(a.balance), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          onTap: _busy ? null : () => _memberActions(a),
        ),
      );

  Future<void> _memberActions(AdminAccount a) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(a.name), subtitle: Text('Balance ${formatPoints(a.balance)}')),
          if (widget.superAdmin || _can('points.topup') || _can('points.take_back'))
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(widget.superAdmin ? 'Top up or remove points' : 'Top up from my stock, or take back'),
              onTap: () => Navigator.pop(ctx, 'adjust'),
            ),
          if (_can('points.create') && a.isAdmin && !a.isSuperAdmin)
            ListTile(
              leading: const Icon(Icons.inventory_2),
              title: Text('Give or take back top-up stock (now ${formatPoints(a.stock)})'),
              onTap: () => Navigator.pop(ctx, 'stock'),
            ),
          if (_can('points.freeze'))
            ListTile(
              leading: Icon(a.frozen ? Icons.lock_open : Icons.lock),
              title: Text(a.frozen ? 'Take points off hold' : 'Put points on hold'),
              onTap: () => Navigator.pop(ctx, 'freeze'),
            ),
          if (_can('points.clear_pin'))
            ListTile(
              leading: const Icon(Icons.password),
              title: const Text('Clear PIN (member sets a new one)'),
              onTap: () => Navigator.pop(ctx, 'clear_pin'),
            ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    final api = AppScope.apiOf(context);
    switch (choice) {
      case 'adjust':
        final input = await askAdjust(context, 'Points for ${a.name}', 'Top up', 'Take back', reasons: _reasons);
        if (input == null) return;
        await _submitKeyed('adjust', a, input, api.adminAdjust);
      case 'stock':
        final input = await askAdjust(context, 'Top-up stock for ${a.name}', 'Give', 'Take back');
        if (input == null) return;
        await _submitKeyed('stock', a, input, api.saStock);
      case 'freeze':
        final reason = await askText(context, a.frozen ? 'Reason for taking off hold' : 'Reason for the hold');
        if (reason == null) return;
        await _submit(() => api.adminFreeze(a.memberId, !a.frozen, reason));
      case 'clear_pin':
        if (!await askSure(context, 'Clear ${a.name}\'s PIN?')) return;
        await _submit(() => api.adminClearPin(a.memberId));
    }
  }

  /// Adds or takes back points or stock. After a lost answer, the same details use the same key again,
  /// so the server can't do it twice.
  Future<void> _submitKeyed(
    String action,
    AdminAccount a,
    ({int amount, String reason, String pin}) input,
    Future<PointsResult> Function(String memberId, int amount, String reason, String pin, String key) call,
  ) {
    final key = _keys.of((action, a.memberId, input.amount, input.reason));
    return _submit(() async {
      final r = await call(a.memberId, input.amount, input.reason, input.pin, key.value);
      key.after(r.ok ? null : r.error);
      return r.error != 'network'
          ? r
          : PointsResult.failure('network', 'We couldn\'t reach AnchorClub, so this may have been saved. '
              'To try again safely, enter the same points and the same reason: it can\'t be done twice.');
    });
  }

  Future<void> _submit(Future<PointsResult> Function() call) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    final r = await call();
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(context, r.ok ? 'Saved.' : r.message);
    _reload();
  }

  static const _labels = {
    'max_per_transfer': 'Most points in one transfer',
    'daily_send_limit': 'Most points a member can send in 24 hours',
    'request_minutes': 'Receive code lasts (minutes)',
    'gift_minutes': 'Send code lasts (minutes)',
    'max_open_codes': 'Open codes per member',
    'actions_per_minute': 'Point actions per member per minute',
    'pin_max_tries': 'Wrong PIN tries before lock',
    'pin_lock_minutes': 'PIN lock (minutes)',
  };

  Widget _settingsTab() {
    final s = _settings!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!_can('points.limits'))
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(_can('points.pause')
                ? 'You don\'t have permission to change these. You can switch transfers off in an emergency.'
                : 'You don\'t have permission to change these.'),
          ),
        SwitchListTile(
          title: const Text('Points move by QR (top-ups too)'),
          value: s['transfers_enabled'] == true,
          onChanged: (v) => _saveSetting('transfers_enabled', v),
        ),
        for (final e in _labels.entries)
          ListTile(
            title: Text(e.value),
            trailing: Text(formatPoints(s[e.key] as num)),
            onTap: () async {
              final v = await askText(context, '${e.value} (now ${s[e.key]})');
              final n = v == null ? null : parsePoints(v);
              if (n != null) _saveSetting(e.key, n);
            },
          ),
      ],
    );
  }

  Future<void> _saveSetting(String key, Object value) async {
    final r = await AppScope.apiOf(context).adminSetSettings({key: value});
    if (!mounted) return;
    showMessage(context, r.ok ? 'Saved.' : r.message);
    _load();
  }

  Widget _check() {
    final a = _audit!;
    if (!a.ok) return Center(child: Text(a.message));
    final balanced = a['balanced'] == true;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          leading: Icon(balanced ? Icons.verified : Icons.warning),
          title: Text(balanced ? 'All points add up.' : 'Points don\'t add up. Check the members listed below.'),
        ),
        ListTile(title: const Text('Created by Super Admins, less removed'), trailing: Text(formatPoints(a['issued'] as num))),
        for (final c in (a['created_by'] as List? ?? const []))
          ListTile(dense: true, title: Text('  ${(c as Map)['who']}'), trailing: Text(formatPoints(c['amount'] as num))),
        ListTile(title: const Text('In member balances'), trailing: Text(formatPoints(a['balances'] as num))),
        ListTile(title: const Text('In admins\' top-up stock'), trailing: Text(formatPoints((a['stock'] as num?) ?? 0))),
        if (a['used_up'] != null)
          ListTile(title: const Text('Used up for rewards and offers'), trailing: Text(formatPoints(a['used_up'] as num))),
        ListTile(title: const Text('Held in open Send codes'), trailing: Text(formatPoints(a['held_in_codes'] as num))),
        for (final m in (a['mismatched_members'] as List? ?? const []))
          ListTile(
            title: Text('${(m as Map)['member']}'),
            subtitle: Text('Balance ${m['balance']}, history ${m['history']}; '
                'stock ${m['stock'] ?? 0}, stock history ${m['stock_history'] ?? 0}'),
          ),
        const SizedBox(height: 12),
        if (_can('points.sweep'))
          OutlinedButton(
          onPressed: () async {
            final r = await AppScope.apiOf(context).adminSweep();
            if (!mounted) return;
            showMessage(context, r.ok ? 'Closed ${r['expired']} expired codes.' : r.message);
            _load();
          },
          child: const Text('Close expired codes now'),
        ),
      ],
    );
  }
}

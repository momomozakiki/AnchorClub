import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';

/// Admin tools. The server checks admin rights on every call; this screen
/// only collects input and shows the answers.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  List<AdminAccount>? _accounts;
  Map<String, dynamic>? _settings;
  PointsResult? _audit;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_accounts == null && _error == null) _load();
  }

  Future<void> _load() async {
    final api = AppScope.apiOf(context);
    try {
      final accounts = await api.adminAccounts();
      final settings = await api.settings();
      final audit = await api.adminAudit();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _settings = settings;
        _audit = audit;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn\'t load the admin data.');
    }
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
        body: _error != null
            ? Center(child: Text(_error!))
            : _accounts == null
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(children: [_members(), _settingsTab(), _check()]),
      ),
    );
  }

  Widget _members() {
    final list = _accounts!;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        itemCount: list.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final a = list[i];
          return ListTile(
            title: Text('${a.name} (${formatMemberNo(a.memberNo)})'),
            subtitle: Text([
              a.email,
              a.status,
              if (a.frozen) 'on hold',
              if (!a.pinSet) 'no PIN',
            ].join(' · ')),
            trailing: Text(formatPoints(a.balance)),
            onTap: () => _memberActions(a),
          );
        },
      ),
    );
  }

  Future<void> _memberActions(AdminAccount a) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(a.name), subtitle: Text('Balance ${formatPoints(a.balance)}')),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Add or remove points'),
            onTap: () => Navigator.pop(ctx, 'adjust'),
          ),
          ListTile(
            leading: Icon(a.frozen ? Icons.lock_open : Icons.lock),
            title: Text(a.frozen ? 'Take points off hold' : 'Put points on hold'),
            onTap: () => Navigator.pop(ctx, 'freeze'),
          ),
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
    PointsResult? r;
    switch (choice) {
      case 'adjust':
        final input = await _askAdjust(a);
        if (input == null) return;
        r = await api.adminAdjust(a.memberId, input.amount, input.reason, newRequestKey());
      case 'freeze':
        final reason = await _askText(a.frozen ? 'Reason for taking off hold' : 'Reason for the hold');
        if (reason == null) return;
        r = await api.adminFreeze(a.memberId, !a.frozen, reason);
      case 'clear_pin':
        if (!await _sure('Clear ${a.name}\'s PIN?')) return;
        r = await api.adminClearPin(a.memberId);
    }
    if (!mounted || r == null) return;
    showMessage(context, r.ok ? 'Saved.' : r.message);
    _load();
  }

  Future<({int amount, String reason})?> _askAdjust(AdminAccount a) async {
    final amount = TextEditingController();
    final reason = TextEditingController();
    var remove = false;
    return showDialog<({int amount, String reason})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Points for ${a.name}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Add')),
                ButtonSegment(value: true, label: Text('Remove')),
              ],
              selected: {remove},
              onSelectionChanged: (v) => set(() => remove = v.first),
            ),
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Points'),
            ),
            TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason (required)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final n = parsePoints(amount.text);
                if (n == null || n < 1 || reason.text.trim().isEmpty) return;
                Navigator.pop(ctx, (amount: remove ? -n : n, reason: reason.text.trim()));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _askText(String label) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: TextField(controller: c, decoration: InputDecoration(labelText: label)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
  }

  Future<bool> _sure(String q) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(q),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes')),
          ],
        ),
      ) ??
      false;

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
        SwitchListTile(
          title: const Text('Members can transfer points'),
          value: s['transfers_enabled'] == true,
          onChanged: (v) => _saveSetting('transfers_enabled', v),
        ),
        for (final e in _labels.entries)
          ListTile(
            title: Text(e.value),
            trailing: Text(formatPoints(s[e.key] as num)),
            onTap: () async {
              final v = await _askText('${e.value} (now ${s[e.key]})');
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
        ListTile(title: const Text('Added by the club, less removed'), trailing: Text(formatPoints(a['issued'] as num))),
        ListTile(title: const Text('In member balances'), trailing: Text(formatPoints(a['balances'] as num))),
        ListTile(title: const Text('Held in open Send codes'), trailing: Text(formatPoints(a['held_in_codes'] as num))),
        for (final m in (a['mismatched_members'] as List? ?? const []))
          ListTile(title: Text('${(m as Map)['member']}'), subtitle: Text('Balance ${m['balance']}, history ${m['history']}')),
        const SizedBox(height: 12),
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

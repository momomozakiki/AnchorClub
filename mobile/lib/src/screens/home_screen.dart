import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';
import 'admin_screen.dart';
import 'history_screen.dart';
import 'pin_screen.dart';
import 'receive_screen.dart';
import 'scan_screen.dart';
import 'send_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.signOut});

  final Future<void> Function() signOut;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  PointsResult? _me;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_me == null) _load();
  }

  Future<void> _load() async {
    final r = await AppScope.apiOf(context).my();
    if (mounted) setState(() => _me = r);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    return Scaffold(
      appBar: AppBar(
        title: const Text('AnchorClub points'),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load),
          IconButton(tooltip: 'Log out', icon: const Icon(Icons.logout), onPressed: widget.signOut),
        ],
      ),
      body: me == null
          ? const Center(child: CircularProgressIndicator())
          : !me.ok
              ? _error(me.message)
              : RefreshIndicator(onRefresh: _load, child: _body(me)),
    );
  }

  Widget _error(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('Try again')),
          ]),
        ),
      );

  Widget _body(PointsResult me) {
    final canUse = me['can_use'] == true;
    final enabled = me['transfers_enabled'] == true;
    final pinSet = me['pin_set'] == true;
    final ready = canUse && enabled && me['frozen'] != true;
    final perms = Perms.of(me);
    String? why;
    if (me['frozen'] == true) {
      why = 'Your points are on hold. Please contact the club.';
    } else if (!canUse) {
      why = 'Your membership is waiting for approval, so points can\'t be moved yet.';
    } else if (!enabled) {
      why = 'Point transfers are switched off by the club for now.';
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(me['name'] as String? ?? '', style: Theme.of(context).textTheme.titleMedium),
        Text('[ Earth Card ID No. ${formatMemberNo(me['member_no'] as num?)} ]'),
        const SizedBox(height: 20),
        Text('Balance', style: Theme.of(context).textTheme.labelLarge),
        Text(
          '${formatPoints(me['balance'] as num)} points',
          key: const Key('balance'),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (me['is_super_admin'] == true)
          Text('${me['is_developer'] == true ? 'Developer' : 'Super Admin'}: your top-ups create new points.',
              key: const Key('super-admin'))
        else if (me['is_admin'] == true)
          Text('Top-up stock: ${formatPoints((me['stock'] as num?) ?? 0)} points', key: const Key('stock')),
        if (why != null) ...[
          const SizedBox(height: 12),
          Text(why, key: const Key('why-not')),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          key: const Key('scan'),
          onPressed: ready ? () => _open(const ScanScreen()) : null,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan a code'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('receive'),
          onPressed: ready ? () => _open(const ReceiveScreen()) : null,
          icon: const Icon(Icons.qr_code),
          label: const Text('Receive: show my code'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('send'),
          onPressed: ready && pinSet && perms.can('points.send') ? () => _open(SendScreen(me: me)) : null,
          icon: const Icon(Icons.card_giftcard),
          label: const Text('Send: make a code to give'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _open(const HistoryScreen()),
          icon: const Icon(Icons.history),
          label: const Text('History'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('pin'),
          onPressed: canUse ? () => _open(const PinScreen()) : null,
          icon: const Icon(Icons.password),
          label: Text(pinSet ? 'Change points PIN' : 'Set points PIN (needed to pay or send)'),
        ),
        if (me['is_admin'] == true && me['is_super_admin'] != true && perms.can('points.request_stock')) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('ask-stock'),
            onPressed: ready ? () => _open(const ReceiveScreen(stock: true)) : null,
            icon: const Icon(Icons.inventory_2),
            label: const Text('Ask a Super Admin for top-up stock'),
          ),
        ],
        if (me['is_admin'] == true && perms.can('points.view_all')) ...[
          const SizedBox(height: 24),
          TextButton.icon(
            key: const Key('admin'),
            onPressed: () => _open(AdminScreen(superAdmin: me['is_super_admin'] == true, perms: perms)),
            icon: const Icon(Icons.admin_panel_settings),
            label: const Text('Admin: points'),
          ),
        ],
      ],
    );
  }
}

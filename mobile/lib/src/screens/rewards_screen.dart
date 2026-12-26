import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../format.dart';
import '../rewards_api.dart';
import '../theme.dart';
import '../widgets.dart';
import 'reward_screen.dart';
import 'voucher_screen.dart';

const pointsAreFree = 'Points are free and have no money value. They are used up when you swap them. '
    'If you buy something from a partner, you pay the partner directly.';

/// "Use points" in the Offers tab: what the member has ready to use, and what they can swap points for.
class RewardsScreen extends StatefulWidget {
  const RewardsScreen({super.key, required this.title, required this.keys, required this.pinSet, required this.onSetPin});

  final Widget title;

  /// Kept by the shell, so leaving after a lost answer doesn't make the retry a second swap.
  final RequestKeys keys;
  final bool pinSet;
  final VoidCallback onSetPin;

  @override
  State<RewardsScreen> createState() => _RewardsScreenState();
}

class _RewardsScreenState extends State<RewardsScreen> {
  RewardsHome? _home;
  String? _problem;
  bool _started = false;
  int _run = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final run = ++_run;
    try {
      final home = await AppScope.rewardsOf(context).home();
      // An older, slower answer must not replace a newer one.
      if (mounted && run == _run) {
        setState(() {
          _home = home;
          _problem = null;
        });
      }
    } on ClubError catch (e) {
      if (!mounted || run != _run) return;
      setState(() => _problem = e.message);
      if (_home != null) showMessage(context, e.message);
    }
  }

  void _retry() {
    setState(() => _problem = null);
    _load();
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) _load();
  }

  void _reward(Reward r) => _open(RewardScreen(
      reward: r, balance: _home!.balance, pinSet: widget.pinSet, requestKey: widget.keys.of((r.id, r.rev)), onSetPin: widget.onSetPin));

  @override
  Widget build(BuildContext context) => LoadView(
        ready: _home != null,
        problem: _problem,
        onRetry: _retry,
        builder: (context) => RefreshIndicator(
          onRefresh: _load,
          edgeOffset: MediaQuery.paddingOf(context).top,
          child: ListView(
            key: const PageStorageKey('rewards-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: tabPadding(context),
            children: [widget.title, ..._parts(_home!)],
          ),
        ),
      );

  List<Widget> _parts(RewardsHome h) {
    final open = [for (final c in h.mine) if (c.state == ClaimState.open) c];
    final past = [for (final c in h.mine) if (c.state != ClaimState.open) c];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 14),
        child: Text('You have ${balanceText(context, h.balance)} points.',
            key: const Key('rewards-balance'), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
      ),
      if (open.isNotEmpty) ..._claims('Ready to use', open),
      if (h.club) ..._rewards('From the club', 'No club rewards right now.', [for (final r in h.rewards) if (r.partner.isEmpty) r]),
      if (h.partners) ..._rewards('From partners', 'No partner offers right now.', [for (final r in h.rewards) if (r.partner.isNotEmpty) r]),
      if (!h.club && !h.partners)
        NoticeCard('Swapping points is turned off for now.${open.isEmpty ? '' : ' What you already have can still be used.'}'),
      if (past.isNotEmpty) ..._claims('Used, cancelled and ended', past),
      const Text(pointsAreFree, style: TextStyle(fontSize: 12, color: AppColors.mute)),
    ];
  }

  List<Widget> _claims(String title, List<Claim> list) => [
        CardHeading(title),
        SoftCard.list(
          child: Column(
            children: withLines([
              for (final c in list)
                MenuRow(
                  key: Key('claim-${c.id}'),
                  icon: c.state == ClaimState.open ? Icons.qr_code_2 : Icons.history,
                  title: c.title,
                  subtitle: switch (c.state) {
                    ClaimState.open => '${c.from}. Use it by ${dayText(c.useBy)}',
                    ClaimState.ended => '${c.from}. Ended ${dayText(c.useBy)}',
                    _ => '${c.from}. ${c.state.label}',
                  },
                  onTap: () => _open(VoucherScreen(claim: c)),
                ),
            ]),
          ),
        ),
      ];

  List<Widget> _rewards(String title, String none, List<Reward> list) => [
        CardHeading(title),
        if (list.isEmpty) SoftCard(child: Text(none)),
        for (final r in list) _rewardCard(r),
      ];

  Widget _rewardCard(Reward r) {
    final no = r.whyNot(_home!.balance);
    return Semantics(
      button: true,
      child: SoftCard(
        padding: EdgeInsets.zero,
        margin: const EdgeInsets.only(bottom: 10),
        child: InkWell(
          key: Key('reward-${r.id}'),
          onTap: () => _reward(r),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
                  Text(r.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  if (r.partner.isNotEmpty) Text(r.partner, style: const TextStyle(fontSize: 13, color: AppColors.mute)),
                  Text('${formatPoints(r.points)} points',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.blue, fontFeatures: tabular)),
                  if (no != null || (r.left ?? 99) <= 5)
                    Text(no ?? 'Only ${r.left} left', style: const TextStyle(fontSize: 12, color: AppColors.mute)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: AppColors.mute),
            ]),
          ),
        ),
      ),
    );
  }
}

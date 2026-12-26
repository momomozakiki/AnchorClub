import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../rewards_api.dart';
import '../theme.dart';
import '../widgets.dart';
import 'voucher_screen.dart';

/// One reward or offer, and the swap with the points PIN.
class RewardScreen extends StatefulWidget {
  const RewardScreen({
    super.key,
    required this.reward,
    required this.balance,
    required this.pinSet,
    required this.requestKey,
    required this.onSetPin,
  });

  final Reward reward;
  final int balance;
  final bool pinSet;
  final RequestKey requestKey;
  final VoidCallback onSetPin;

  @override
  State<RewardScreen> createState() => _RewardScreenState();
}

class _RewardScreenState extends State<RewardScreen> {
  final _pin = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _swap() async {
    if (_busy) return;
    if (!RegExp(r'^\d{6}$').hasMatch(_pin.text)) {
      showMessage(context, 'Enter your 6-digit points PIN.');
      return;
    }
    setState(() => _busy = true);
    final r = await AppScope.rewardsOf(context)
        .swap(widget.reward.id, widget.reward.rev, _pin.text, widget.requestKey.value);
    widget.requestKey.after(r.ok ? null : r.error);
    if (!mounted) return;
    _pin.clear();
    setState(() => _busy = false);
    if (r.ok) {
      // In the place of this page: Back goes to the list, not to a second swap.
      Navigator.of(context)
          .pushReplacement(MaterialPageRoute<void>(builder: (_) => VoucherScreen(claim: claimOf(r), isNew: true)));
    } else if (r.error != 'network') {
      showMessage(context, r.message);
      // The page behind asks again and shows the new price, or that it is gone.
      if (const {'changed', 'gone', 'none_left', 'limit', 'not_enough', 'not_open'}.contains(r.error)) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reward;
    // After a lost answer the points may be gone already, so only trying again makes sense, whatever the old balance says.
    final unsure = widget.requestKey.unsure;
    final no = unsure ? null : r.whyNot(widget.balance);
    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) showMessage(context, 'Please wait for the answer.');
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Use points')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
          children: [
            SoftCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                Semantics(header: true, child: Text(r.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                Text(r.partner.isEmpty ? 'From the club' : r.partner, style: const TextStyle(color: AppColors.mute)),
                Text('${formatPoints(r.points)} points',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.blue, fontFeatures: tabular)),
                if (r.about.isNotEmpty) Text(r.about),
                ...labelled('How to use it', r.howToUse),
                ...labelled('Where', r.partnerAbout),
              ]),
            ),
            SoftCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
                if (r.useBy.isNotEmpty) Text('If you swap today, use it by ${dayText(r.useBy)}.'),
                if (r.perMember != null) Text(r.perMember == 1 ? 'One for each member.' : 'Up to ${r.perMember} for each member.'),
                if ((r.left ?? 0) > 0) Text('${formatPoints(r.left!)} left.'),
                Text(r.partner.isEmpty
                    ? 'You can cancel it until it is used, and get your points back.'
                    : 'After the swap, only the club can cancel it and give the points back.'),
              ]),
            ),
            if (no != null)
              NoticeCard('$no.', textKey: const Key('why-not'))
            else if (!widget.pinSet)
              NoticeCard('You need a points PIN first.',
                  textKey: const Key('no-pin'),
                  icon: Icons.lock_outline,
                  action: 'Set points PIN',
                  onAction: () {
                    Navigator.of(context).pop();
                    widget.onSetPin();
                  })
            else ...[
              if (!unsure)
                Text('You have ${balanceText(context, widget.balance)} points. After this you have '
                    '${balanceText(context, widget.balance - r.points)}.'),
              const SizedBox(height: 14),
              PinField(key: const Key('pin'), controller: _pin, enabled: !_busy),
              const SizedBox(height: 20),
              if (_busy)
                const Padding(padding: EdgeInsets.only(bottom: 14), child: LinearProgressIndicator())
              else if (unsure)
                const NoticeCard(
                  'We couldn\'t reach AnchorClub, so this may have gone through. Trying again here is safe: '
                  'the points can\'t be used twice. If it worked, you also find it under Ready to use.',
                  textKey: Key('unsure'),
                  icon: Icons.cloud_off_outlined,
                ),
              FilledButton(
                key: const Key('swap'),
                onPressed: _busy ? null : _swap,
                child: Text('Swap ${formatPoints(r.points)} points', textAlign: TextAlign.center),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A small heading with its text, or nothing when the text is empty.
List<Widget> labelled(String title, String text) => text.isEmpty
    ? const []
    : [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          Text(text),
        ]),
      ];

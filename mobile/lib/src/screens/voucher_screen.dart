import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../format.dart';
import '../points_api.dart';
import '../qr_payload.dart';
import '../rewards_api.dart';
import '../theme.dart';
import '../widgets.dart';
import 'admin_dialogs.dart';
import 'reward_screen.dart';

/// Something the member swapped points for: its code for the counter, and what they can do with it themselves.
class VoucherScreen extends StatefulWidget {
  const VoucherScreen({super.key, required this.claim, this.isNew = false});

  final Claim claim;

  /// Just swapped.
  final bool isNew;

  @override
  State<VoucherScreen> createState() => _VoucherScreenState();
}

class _VoucherScreenState extends State<VoucherScreen> {
  late Claim _claim = widget.claim;
  bool _busy = false;

  Future<void> _act(String question, Future<PointsResult> Function(RewardsApi api) call) async {
    if (_busy || !await askSure(context, question) || !mounted) return;
    setState(() => _busy = true);
    final api = AppScope.rewardsOf(context);
    final r = await call(api);
    var now = r.ok ? claimOf(r) : null;
    // A lost answer may have worked, and staff may have been first: show how it stands.
    if (now == null) {
      try {
        now = (await api.home()).mine.where((c) => c.id == _claim.id).firstOrNull;
      } on ClubError {
        // The message about the action itself says enough.
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _claim = now ?? _claim;
    });
    if (!r.ok) showMessage(context, r.message);
  }

  @override
  Widget build(BuildContext context) {
    final c = _claim;
    return Scaffold(
      appBar: AppBar(title: Text(c.state.label)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (widget.isNew && c.state == ClaimState.open)
            NoticeCard('Swapped for ${formatPoints(c.points)} points. You find it again under Offers, Ready to use.',
                textKey: const Key('swapped'), icon: Icons.check),
          SoftCard(
            child: Column(children: [
              Text(c.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              Text(c.from, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mute)),
              const SizedBox(height: 8),
              if (c.state == ClaimState.open) ...[
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: QrImageView(
                      data: rewardQr(c.code), size: 200, backgroundColor: Colors.white, semanticsLabel: 'QR code for the counter'),
                ),
                SelectableText(c.shownCode,
                    key: const Key('voucher-code'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 2)),
                const SizedBox(height: 4),
                Text(c.partner.isEmpty ? 'Show this to club staff.' : 'Show this to the partner or to club staff.', textAlign: TextAlign.center),
                Text('Use it by ${dayText(c.useBy)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ] else
                Text(_what(c), key: const Key('voucher-state'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
          if (c.about.isNotEmpty || c.howToUse.isNotEmpty || c.partnerAbout.isNotEmpty)
            SoftCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                if (c.about.isNotEmpty) Text(c.about),
                ...labelled('How to use it', c.howToUse),
                ...labelled('Where', c.partnerAbout),
              ]),
            ),
          if (_busy) const Padding(padding: EdgeInsets.only(bottom: 14), child: LinearProgressIndicator()),
          if (c.useNow) ...[
            Text('At ${c.partner} now, and they can\'t check the code? Press this while they watch.'),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('use-now'),
              onPressed: _busy
                  ? null
                  : () => _act('Mark "${c.title}" as used now? Only do this in front of ${c.partner}. You can\'t use it again after this.',
                      (api) => api.useNow(c.id)),
              child: const Text('Use now'),
            ),
          ],
          if (c.ownCancel)
            OutlinedButton(
              key: const Key('cancel-claim'),
              onPressed: _busy
                  ? null
                  : () => _act('Cancel "${c.title}" and get ${formatPoints(c.points)} points back?', (api) => api.cancel(c.id)),
              child: const Text('Cancel and get my points back', textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }

  String _what(Claim c) => switch (c.state) {
        ClaimState.used => c.usedAt == null ? 'Used.' : 'Used on ${formatDate(c.usedAt!)}, ${formatTime(c.usedAt!)}.',
        ClaimState.cancelled => 'You got ${formatPoints(c.points)} points back.${c.note.isEmpty ? '' : ' The club wrote: “${c.note}”'}',
        _ => 'The last day was ${dayText(c.useBy)}. Please ask the club if you couldn\'t use it in time.',
      };
}

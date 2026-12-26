import 'package:material_ui/material_ui.dart';

import '../access.dart';
import '../activity_row.dart';
import '../app_scope.dart';
import '../introductions_api.dart' show waitingText;
import '../member_data.dart';
import '../my_card.dart';
import '../theme.dart';
import '../widgets.dart';
import 'update_screen.dart';

/// The Home tab: the Earth Card, up to four tiles, Member companies, introductions and rewards (none for a feature that is turned off) and the latest activity.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.access,
    required this.data,
    required this.onSend,
    required this.onReceive,
    required this.onNews,
    required this.onOffers,
    required this.onRewards,
    required this.onCompanies,
    required this.onBusiness,
    required this.onHistory,
    required this.onSetPin,
    this.onTopUp,
  });

  final Access access;
  final MemberData data;
  final VoidCallback onSend;
  final VoidCallback onReceive;
  final VoidCallback onNews;
  final VoidCallback onOffers;
  final VoidCallback onRewards;
  final VoidCallback onCompanies;
  final VoidCallback onBusiness;
  final VoidCallback onHistory;
  final VoidCallback onSetPin;

  /// Given while Chat has Top up's place in the bottom bar: then Top up is a tile, in place of Offers.
  final VoidCallback? onTopUp;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: data.refresh,
        edgeOffset: MediaQuery.paddingOf(context).top,
        child: ListView(
          key: const PageStorageKey('home-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: tabPadding(context),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(2, 12, 2, 14),
              child: Row(children: [
                AppLogo(size: 34),
                SizedBox(width: 10),
                Text('AnchorClub', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ]),
            ),
            MyCard(data),
            const SizedBox(height: 14),
            if (data.problem != null)
              NoticeCard('These figures may be old. ${data.problem}',
                  icon: Icons.cloud_off_outlined, action: 'Refresh', onAction: data.refresh),
            if (data.appNews.version case final version?)
              NoticeCard('There is a newer app, version $version. $keepChatsNote',
                  textKey: const Key('new-app'), icon: Icons.system_update_outlined, action: 'Get it', onAction: () => openSite(context, data.appNews.page('app'))),
            if (access.blocked != null)
              NoticeCard(access.blocked!, textKey: const Key('why-not'))
            else if (!access.pinSet)
              NoticeCard('Set a 6-digit points PIN. You need it to pay or send.',
                  textKey: const Key('no-pin'), icon: Icons.lock_outline, action: 'Set points PIN', onAction: onSetPin),
            _tiles(),
            const SizedBox(height: 14),
            // The club's main purpose, so it has its own row and not a fifth small tile.
            if (access.hasCompanies)
              SoftCard.list(
                child: MenuRow(
                    key: const Key('companies'),
                    icon: Icons.business_center_outlined,
                    title: 'Member companies',
                    subtitle: 'Find a member by profession or service',
                    onTap: onCompanies),
              ),
            if (data.showsBusiness)
              SoftCard.list(
                child: MenuRow(
                    key: const Key('business'),
                    icon: Icons.handshake_outlined,
                    title: 'Introductions and deals',
                    subtitle: data.business.introductions + data.business.deals > 0
                        ? waitingText(data.business)
                        : 'Bring two members together',
                    onTap: onBusiness),
              ),
            if (data.showsRewards)
              SoftCard.list(
                child: MenuRow(
                    key: const Key('rewards'),
                    icon: Icons.card_giftcard,
                    title: 'Use your points',
                    subtitle: switch (data.rewards.open) {
                      0 => 'Rewards from the club and offers from partners',
                      1 => 'You have 1 reward ready to use',
                      final n => 'You have $n rewards ready to use',
                    },
                    onTap: onRewards),
              ),
            CardHeading('Recent activity',
                action: TextButton(key: const Key('see-all'), onPressed: onHistory, child: const Text('See all'))),
            _activity(),
          ],
        ),
      );

  Widget _tiles() {
    Widget tile(String key, IconData icon, String label, Color back, Color fore, String? blocked, VoidCallback onTap) =>
        Expanded(child: _Tile(key: Key(key), icon: icon, label: label, back: back, fore: fore, blocked: blocked, onTap: onTap));
    return Row(
      spacing: 8,
      children: [
        if (access.hasSend) tile('send', Icons.send_outlined, 'Send', AppColors.pale, AppColors.skyTop, access.sendBlocked, onSend),
        tile('receive', Icons.download, 'Receive', AppColors.navy, Colors.white, access.blocked, onReceive),
        if (access.hasNews) tile('news', Icons.newspaper, 'News', AppColors.gold, AppColors.navy, access.newsBlocked, onNews),
        if (onTopUp != null)
          tile('top-up', Icons.add_circle_outline, 'Top up', AppColors.blue, Colors.white, null, onTopUp!)
        else if (access.hasOffers)
          tile('offers', Icons.confirmation_number_outlined, 'Offers', AppColors.blue, Colors.white, access.offersBlocked, onOffers),
      ],
    );
  }

  Widget _activity() {
    final rows = data.activity;
    if (rows == null) {
      return data.activityFailed
          ? const NoticeCard('Couldn\'t load your activity. Pull down to try again.', icon: Icons.cloud_off_outlined)
          : const SoftCard(child: Center(child: CircularProgressIndicator()));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // With no connection at all, the notice under the card already says it.
      if (data.activityFailed && data.problem == null)
        NoticeCard('This list may be old. We couldn\'t load your latest activity.',
            icon: Icons.cloud_off_outlined, action: 'Refresh', onAction: data.refresh),
      if (rows.isEmpty)
        const SoftCard(child: Text('No point movements yet.'))
      else
        SoftCard.list(child: Column(children: withLines([for (final e in rows.take(5)) ActivityRow(e)]))),
    ]);
  }
}

/// One of the four shortcuts. When [blocked] it is dimmed, and a tap says why instead of opening anything.
class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.icon,
    required this.label,
    required this.back,
    required this.fore,
    this.blocked,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color back;
  final Color fore;
  final String? blocked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final off = blocked != null;
    return Semantics(
      button: true,
      hint: off ? 'Not available. $blocked' : null,
      child: SoftCard(
        margin: EdgeInsets.zero,
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: off ? () => showMessage(context, blocked!) : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Column(children: [
              Opacity(opacity: off ? .4 : 1, child: IconDot(icon, back: back, fore: fore)),
              const SizedBox(height: 6),
              Text(label,
                  maxLines: 1,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: off ? AppColors.mute : AppColors.navy)),
            ]),
          ),
        ),
      ),
    );
  }
}

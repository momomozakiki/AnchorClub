import 'package:material_ui/material_ui.dart';

import '../access.dart';
import '../app_scope.dart';
import '../app_version.dart';
import '../cards/card_designs.dart';
import '../chat/chat_hub.dart';
import '../display_name.dart';
import '../element.dart';
import '../format.dart';
import '../member_data.dart';
import '../server_message.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_parts.dart';
import 'close_account_screen.dart';
import 'update_screen.dart';

/// The Me tab: who is signed in, and their settings in sections.
class MeScreen extends StatelessWidget {
  const MeScreen({
    super.key,
    required this.access,
    required this.data,
    required this.onDisplayName,
    required this.onCardDesign,
    required this.onHistory,
    required this.onPin,
    required this.onNews,
    required this.onOffers,
    required this.onRewards,
    required this.onCounter,
    required this.onCompanies,
    required this.onMyCompanies,
    required this.onBusiness,
    required this.onAdmin,
    required this.onTypeCode,
    required this.signOut,
    required this.signOutEverywhere,
    this.chat,
  });

  final Access access;
  final MemberData data;
  final VoidCallback onDisplayName;
  final VoidCallback onCardDesign;
  final VoidCallback onHistory;
  final VoidCallback onPin;
  final VoidCallback onNews;
  final VoidCallback onOffers;
  final VoidCallback onRewards;
  final VoidCallback onCounter;
  final VoidCallback onCompanies;
  final VoidCallback onMyCompanies;
  final VoidCallback onBusiness;
  final VoidCallback onAdmin;

  /// Asks for the code of two-step login again, after "Not now".
  final VoidCallback onTypeCode;
  final Future<void> Function() signOut;
  final Future<void> Function() signOutEverywhere;

  /// Null while there is no chat in the app.
  final ChatHub? chat;

  Future<void> _logOut(BuildContext context) async {
    if (chat?.sync != null) return _logOutWithChats(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need your email and password to log in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          FilledButton(key: const Key('log-out-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Log out')),
        ],
      ),
    );
    if (sure == true) await signOut();
  }

  /// This phone may hold the only copy, so it asks (docs/chat.md, F13).
  Future<void> _logOutWithChats(BuildContext context) async {
    final what = await askWhat(
      context,
      'Log out',
      const [
        (key: 'keep', icon: Icons.lock_outline, label: 'Keep chats on this phone, locked'),
        (key: 'remove', icon: Icons.delete_outline, label: 'Remove them'),
      ],
      top: const Text('This phone may hold the only copy of your chats. Kept chats open only when you log in here again.'),
    );
    if (what == null || !context.mounted) return;
    if (what == 'remove') {
      if (!await askFirst(context,
          title: 'Remove your chats?', text: 'All your chats go from this phone. Nobody can bring them back, also not the club.', yes: 'Remove and log out')) {
        return;
      }
      await chat!.removeAll();
    }
    await signOut();
  }

  Future<void> _everywhere(BuildContext context) async {
    if (!await askFirst(context,
        title: 'Log out everywhere?',
        text: 'Every phone and browser that uses your account is logged out, this one too. For example, when you lost a phone. Chats stay on the phones, and open only for you.',
        yes: 'Log out everywhere')) {
      return;
    }
    try {
      await signOutEverywhere();
    } catch (_) {
      if (context.mounted) showMessage(context, noConnection);
    }
  }

  @override
  Widget build(BuildContext context) => TabList(children: [
        const TabTitle('Me'),
        SoftCard(child: _who()),
        ..._section('My card', [
          MenuRow(
              key: const Key('change-name'),
              icon: Icons.badge_outlined,
              title: 'Display name',
              value: data.shownName,
              onTap: onDisplayName),
          MenuRow(
              key: const Key('card-design'),
              icon: Icons.palette_outlined,
              title: 'Card design',
              value: cardDesignOf(data.cardDesign, data.cardElement).label,
              onTap: onCardDesign),
        ]),
        ..._section('Points', [
          MenuRow(key: const Key('history'), icon: Icons.history, title: 'History', onTap: onHistory),
          MenuRow(
              key: const Key('pin'),
              icon: Icons.lock_outline,
              title: 'Points PIN',
              value: access.pinSet ? 'Set' : 'Not set',
              blocked: access.pinBlocked,
              onTap: onPin),
        ]),
        if (access.hasNews || access.hasOffers || access.hasCompanies || data.showsRewards || data.rewards.counter)
          ..._section('Club', [
            if (access.hasCompanies) ...[
              MenuRow(
                  key: const Key('me-companies'),
                  icon: Icons.business_center_outlined,
                  title: 'Member companies',
                  onTap: onCompanies),
              MenuRow(
                  key: const Key('me-my-companies'), icon: Icons.storefront_outlined, title: 'My companies', onTap: onMyCompanies),
            ],
            if (data.showsBusiness)
              MenuRow(key: const Key('me-business'), icon: Icons.handshake_outlined, title: 'Introductions and deals', onTap: onBusiness),
            if (access.hasNews) MenuRow(key: const Key('me-news'), icon: Icons.newspaper, title: 'News', onTap: onNews),
            if (access.hasOffers)
              MenuRow(
                  key: const Key('me-offers'),
                  icon: Icons.confirmation_number_outlined,
                  title: 'My offers',
                  onTap: onOffers),
            if (data.showsRewards)
              MenuRow(
                  key: const Key('me-rewards'),
                  icon: Icons.card_giftcard,
                  title: 'Use your points',
                  value: data.rewards.open == 0 ? null : '${data.rewards.open} ready',
                  onTap: onRewards),
            if (data.rewards.counter)
              MenuRow(
                  key: const Key('me-counter'),
                  icon: Icons.verified_outlined,
                  title: 'Confirm a code',
                  subtitle: 'When a member uses a reward or offer',
                  onTap: onCounter),
          ]),
        if (access.canOpenAdmin)
          ..._section('Admin', [
            MenuRow(key: const Key('admin'), icon: Icons.admin_panel_settings_outlined, title: 'Admin tools', onTap: onAdmin),
          ]),
        if (data.twoStep?.due case final due?)
          ..._section('Staff', [
            MenuRow(
                key: const Key('two-step'),
                icon: Icons.phonelink_lock_outlined,
                title: 'Two-step login',
                subtitle: due == 'code' ? 'Type your code to use the staff tools.' : 'Set it up on the website, under Profile. Then log in here again.',
                onTap: due == 'code' ? onTypeCode : null),
          ]),
        ..._section('Account', [
          MenuRow(
              key: const Key('registered-name'),
              icon: Icons.person_outline,
              title: 'Registered name',
              subtitle: registeredNameNote,
              value: data.registeredName),
          MenuRow(
              key: const Key('log-out-all'),
              icon: Icons.phonelink_erase_outlined,
              title: 'Log out everywhere',
              subtitle: 'For a lost phone',
              onTap: () => _everywhere(context)),
          MenuRow(
              key: const Key('close-account'),
              icon: Icons.person_remove_outlined,
              title: 'Delete my account',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CloseAccountScreen(page: data.appNews.page('delete-account'))))),
        ]),
        ..._section('About', [
          MenuRow(
              key: const Key('privacy'),
              icon: Icons.privacy_tip_outlined,
              title: 'Privacy notice',
              onTap: () => openSite(context, data.appNews.page('privacy'))),
          MenuRow(
              key: const Key('app-version'),
              icon: Icons.system_update_outlined,
              title: 'App version',
              subtitle: data.appNews.version == null ? null : 'Version ${data.appNews.version} is ready. Tap to get it.',
              value: appVersion,
              onTap: data.appNews.version == null ? null : () => openSite(context, data.appNews.page('app'))),
        ]),
        const SizedBox(height: 10),
        SoftCard.list(
          child: MenuRow(key: const Key('log-out'), icon: Icons.logout, title: 'Log out', onTap: () => _logOut(context)),
        ),
      ]);

  List<Widget> _section(String title, List<Widget> rows) =>
      [CardHeading(title), SoftCard.list(child: Column(children: withLines(rows)))];

  Widget _who() {
    final name = data.shownName.trim();
    final e = data.cardElement;
    const small = TextStyle(fontSize: 13, color: AppColors.mute, fontFeatures: tabular);
    return Row(children: [
      ExcludeSemantics(
        child: CircleAvatar(
          radius: 32,
          backgroundColor: AppColors.blue,
          child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          Text('Earth Card ID No. ${formatMemberNo(access.memberNo)}', style: small),
          Text(
              access.isSuperAdmin
                  ? '${access.roleName}, all elements'
                  : [if (e != null) 'Element: ${e.label}', if (access.isAdmin) 'Admin'].join(', '),
              style: small),
        ]),
      ),
      if (e != null) ExcludeSemantics(child: ElementCoin(e)),
    ]);
  }
}

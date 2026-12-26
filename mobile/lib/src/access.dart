import 'chat/chat_hub.dart' show ChatRights, noChatRights;
import 'points_api.dart';

/// What the signed-in person can do right now, and why not. The one place for these rules, so the
/// bottom bar, the tiles and the Top up sheet can never disagree. The server checks everything again.
class Access {
  Access(this.me) : perms = Perms.of(me);

  final PointsResult me;
  final Perms perms;

  /// The name the club registered. For the card and Me, use MemberData.shownName instead.
  String get registeredName => me['name'] as String? ?? '';

  num? get memberNo => me['member_no'] as num?;

  bool get canUse => me['can_use'] == true;
  bool get pinSet => me['pin_set'] == true;
  bool get isAdmin => me['is_admin'] == true;
  bool get isSuperAdmin => me['is_super_admin'] == true;

  /// Why no points can be moved at all, or null. Stops Scan, Receive, Send, Top up and stock requests.
  String? get blocked {
    if (me['frozen'] == true) return 'Your points are on hold. Please contact the club.';
    if (!canUse) return 'Your membership is waiting for approval, so points can\'t be moved yet.';
    if (me['transfers_enabled'] != true) return 'Point transfers are switched off by the club for now.';
    return null;
  }

  /// The features a member uses. The club can turn each one off for everybody (website: Settings > Features).
  /// The server then leaves its permission out, and the app hides the feature instead of showing it blocked.
  bool get hasSend => perms.can('points.send');
  bool get hasNews => perms.can('news.read');
  bool get hasOffers => perms.can('offers.use');
  bool get hasCompanies => perms.can('companies.use');

  bool get hasIntroductions => perms.can('introductions.use');
  bool get hasDeals => perms.can('deals.use');

  /// Something to swap points for: club rewards, partner offers, or both.
  bool get hasRewards => perms.can('rewards.use') || perms.can('partner_offers.use');

  /// Only from a server that sends its list: one from before that has no chat.
  bool get hasChat => me['permissions'] is List && perms.can('chat.use');
  /// What this person may do in chat besides writing.
  ChatRights get chatRights => me['permissions'] is List
      ? (staff: isAdmin, openGroups: hasChat && perms.can('chat.open_groups'), moderate: perms.can('chat.moderate'), settings: perms.can('chat.settings'), names: isSuperAdmin)
      : noChatRights;

  static const notOpen = 'This is turned off by the club for now.';
  static const sendOff = 'Sending points to other members is turned off by the club for now.';

  String? get sendBlocked => blocked ?? (hasSend ? null : sendOff);

  String? get pinBlocked => canUse ? null : blocked;

  String? get newsBlocked => hasNews ? null : notOpen;
  String? get offersBlocked => hasOffers ? null : notOpen;

  bool get canAskStock => isAdmin && !isSuperAdmin && perms.can('points.request_stock');
  bool get canOpenAdmin => isAdmin && perms.can('points.view_all');

  /// Without it a scanned code can only be paid from the admin's own points, which isn't a top-up.
  bool get canTopUpByScan => isSuperAdmin || perms.can('points.topup');

  /// Topping up from the member list doesn't use the admin's own points, so [blocked] doesn't stop it.
  bool get canChooseMember =>
      canOpenAdmin && (isSuperAdmin || perms.can('points.topup') || perms.can('points.take_back'));

  String get roleName => me['is_developer'] == true
      ? 'Developer'
      : isSuperAdmin
          ? 'Super Admin'
          : isAdmin
              ? 'Admin'
              : 'Member';
}

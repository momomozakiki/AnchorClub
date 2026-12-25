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

  String? get sendBlocked =>
      blocked ?? (perms.can('points.send') ? null : 'You don\'t have permission to send points.');

  String? get pinBlocked => canUse ? null : blocked;

  String? get newsBlocked => perms.can('news.read') ? null : 'You don\'t have permission to read News.';
  String? get offersBlocked => perms.can('offers.use') ? null : 'You don\'t have permission to use offers.';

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

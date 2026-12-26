import 'package:material_ui/material_ui.dart';

import 'access.dart';
import 'app_version.dart';
import 'club_api.dart';
import 'element.dart';
import 'introductions_api.dart';
import 'points_api.dart';
import 'rewards_api.dart';
import 'two_step.dart';

/// The signed-in member's points, profile and latest activity: loaded once by the shell and shared by its tabs.
class MemberData extends ChangeNotifier {
  MemberData(this._points, this._club, this._rewards, this._introductions);

  final PointsApi _points;
  final ClubApi _club;
  final RewardsApi _rewards;
  final IntroductionsApi _introductions;

  /// Null until the first answer and once signed out. Otherwise keeps the last good answer when a later
  /// refresh fails; [problem] then says so.
  Access? access;

  /// Why the last refresh failed, or null.
  String? problem;

  List<LedgerEntry>? activity;
  bool activityFailed = false;

  /// What they can still use and whether they confirm codes, also while rewards are turned off. Keeps the last good answer.
  MyRewards rewards = (open: 0, counter: false);

  /// The Offers tab has a part for swapping points: when that is on, or while something is left to use.
  bool get showsRewards => access?.hasRewards == true || rewards.open > 0;

  /// The introductions and deals that wait for them, and whether they have any. Keeps the last good answer.
  Business business = (introductions: 0, deals: 0, any: false);

  /// Shown while one of the two is on, or while they have something from before.
  bool get showsBusiness => access?.hasIntroductions == true || access?.hasDeals == true || business.any;

  /// Null while unknown; then only the coin is missing.
  ClubElement? element;

  /// The name the member chose for their own card, or null.
  String? displayName;

  /// The look they chose for their card, or null for the usual one.
  String? cardDesign;

  /// True after an admin reset their password: they choose their own before anything else, as on the website.
  bool mustChangePassword = false;

  /// Staff only: where they stand with two-step login. Null for members.
  TwoStep? twoStep;

  /// Whether there is a newer app. Asked at the start and then every few hours.
  AppNews appNews = const AppNews();
  DateTime? _appAsked;

  /// The profile has answered once, or failed to. Until then the app can't know about [mustChangePassword],
  /// so it shows nothing yet. After a failure it opens, and the next refresh asks again.
  bool profileAsked = false;

  /// The element on their card. A Super Admin has all five, so none is shown.
  ClubElement? get cardElement => access?.isSuperAdmin == true ? null : element;

  String get registeredName => access?.registeredName ?? '';

  /// The name on the member's own card and in Me. Always read it from here. Screens where points
  /// move never use it: they show the server's text, with the registered name.
  String get shownName => displayName ?? registeredName;

  int _run = 0;

  /// Goes up with every save, so an answer that was read before it can't bring the old value back.
  int _saves = 0;
  bool _gone = false;

  Future<void> refresh() async {
    final run = ++_run;
    await Future.wait([_loadMe(run), _loadActivity(run), _loadProfile(run), _loadRewards(run), _loadBusiness(run), _loadAppNews()]);
  }

  Future<void> _loadMe(int run) async {
    final r = await _points.my();
    // An older, slower answer must not replace a newer balance.
    if (run != _run) return;
    if (r.ok) {
      access = Access(r);
    } else if (r.error == 'not_signed_in') {
      access = null; // the old figures no longer count
    }
    problem = r.ok ? null : r.message;
    _tell();
  }

  Future<void> _loadActivity(int run) async {
    List<LedgerEntry>? rows;
    try {
      rows = await _points.history();
    } catch (_) {
      // Shown on the card as "couldn't load"; the balance doesn't depend on it.
    }
    if (run != _run) return;
    activityFailed = rows == null;
    activity = rows ?? activity;
    _tell();
  }

  Future<void> _loadRewards(int run) async {
    final r = await _rewards.me();
    if (run != _run || r == null) return;
    rewards = r;
    _tell();
  }

  Future<void> _loadBusiness(int run) async {
    final r = await _introductions.me();
    if (run != _run || r == null) return;
    business = r;
    _tell();
  }

  Future<void> _loadAppNews() async {
    final asked = _appAsked, now = DateTime.now();
    if (asked != null && now.difference(asked).inHours < 6) return;
    _appAsked = now;
    try {
      appNews = await _club.appNews();
      _tell();
    } on ClubError {
      _appAsked = asked; // asked again with the next refresh
    }
  }

  Future<void> _loadProfile(int run) async {
    final saves = _saves;
    try {
      final p = await _club.myProfile();
      if (run != _run) return;
      element = p.element;
      mustChangePassword = p.mustChangePassword;
      twoStep = p.twoStep;
      if (saves == _saves) {
        displayName = p.displayName;
        cardDesign = p.cardDesign;
      }
    } on ClubError {
      // Keeps what was there before.
    } finally {
      if (run == _run) {
        profileAsked = true;
        _tell();
      }
    }
  }

  /// The code was right: opens at once, and the refresh brings what staff have.
  Future<void> codeTyped() {
    twoStep = twoStep?.typed;
    _tell();
    return refresh();
  }

  Future<void> recoverTwoStep(String code) => _club.recoverTwoStep(code);

  /// The member has chosen their own password.
  void passwordChanged() {
    mustChangePassword = false;
    _tell();
    refresh();
  }

  /// Throws a [ClubError] when it wasn't saved.
  Future<void> saveDisplayName(String name) async {
    final saved = await _club.setDisplayName(name);
    _saves++;
    displayName = saved;
    _tell();
  }

  /// Shows the new look at once. When it can't be saved, puts the old one back and throws a [ClubError].
  Future<void> saveCardDesign(String design) async {
    final before = cardDesign;
    _saves++;
    cardDesign = design;
    _tell();
    try {
      cardDesign = await _club.setCardDesign(design);
    } on ClubError {
      cardDesign = before;
      rethrow;
    } finally {
      _saves++;
      _tell();
    }
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

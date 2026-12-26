import 'dart:async';

import 'package:anchorclub_mobile/src/app_version.dart';
import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/element.dart';
import 'package:anchorclub_mobile/src/two_step.dart';

/// A small in-memory stand-in for the club's news, offers and profile.
class FakeClubApi implements ClubApi {
  final calls = <String>[];
  List<NewsPost> posts = [];
  List<Offer> codes = [];
  final redeemed = <String>{};
  ClubElement? element = ClubElement.earth;
  String? displayName;
  String? cardDesign;
  bool mustChangePassword = false;
  TwoStep? twoStep;
  AppNews news026 = const AppNews();

  /// The recovery code that is accepted. It leaves them to set two-step login up again.
  String recoveryCode = 'ABCD-2345';

  /// Asking for the account to be deleted.
  AccountClosing closing = (on: true, asked: null, from: null, points: 0, staff: false);
  String? closingNote;

  /// Every call fails with this message while it is set.
  String? failure;

  /// The database step for display names and card designs hasn't been run.
  bool step016Missing = false;

  /// Holds redeem() and setCardDesign() open until completed.
  Completer<void>? gate;

  void _call(String name) {
    calls.add(name);
    if (failure != null) throw ClubError(failure!);
  }

  @override
  Future<AccountClosing> accountClosing() async {
    _call('accountClosing');
    return closing;
  }

  @override
  Future<AccountClosing> askAccountClosing(String note) async {
    _call('askAccountClosing');
    closingNote = note;
    return closing = (on: closing.on, asked: DateTime.now(), from: DateTime.now().add(const Duration(days: 7)), points: closing.points, staff: closing.staff);
  }

  @override
  Future<AccountClosing> stopAccountClosing() async {
    _call('stopAccountClosing');
    return closing = (on: closing.on, asked: null, from: null, points: closing.points, staff: closing.staff);
  }

  @override
  Future<List<NewsPost>> news() async {
    _call('news');
    return posts;
  }

  @override
  Future<List<Offer>> offers() async {
    _call('offers');
    return codes;
  }

  @override
  Future<Set<String>> myRedemptions() async {
    _call('myRedemptions');
    return {...redeemed};
  }

  @override
  Future<void> redeem(String offerId) async {
    _call('redeem:$offerId');
    await gate?.future;
    if (!redeemed.add(offerId)) throw ClubError(clubMessage('23505'));
  }

  @override
  Future<MyProfile> myProfile() async {
    _call('myProfile');
    return (element: element, displayName: displayName, cardDesign: cardDesign, mustChangePassword: mustChangePassword, twoStep: twoStep);
  }

  @override
  Future<AppNews> appNews() async => news026;

  @override
  Future<void> recoverTwoStep(String code) async {
    _call('recoverTwoStep:$code');
    if (code != recoveryCode) throw const ClubError('This recovery code is wrong or was used already.');
    twoStep = const TwoStep(on: true, setUp: false, done: false, due: 'set_up');
  }

  @override
  Future<String?> setDisplayName(String name) async {
    _call('setDisplayName:$name');
    if (step016Missing) throw ClubError(clubMessage('PGRST202', notReady: displayNamesOff));
    return displayName = name.isEmpty ? null : name;
  }

  @override
  Future<String?> setCardDesign(String design) async {
    _call('setCardDesign:$design');
    await gate?.future;
    if (step016Missing) throw ClubError(clubMessage('42883', notReady: cardDesignsOff));
    return cardDesign = design;
  }
}

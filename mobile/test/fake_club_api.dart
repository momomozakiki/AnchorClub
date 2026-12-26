import 'dart:async';

import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/element.dart';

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
    return (element: element, displayName: displayName, cardDesign: cardDesign, mustChangePassword: mustChangePassword);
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

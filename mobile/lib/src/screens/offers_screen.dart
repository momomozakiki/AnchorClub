import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../ticket.dart';
import '../widgets.dart';

/// "My offers" in the Offers tab: the promo codes for this member's element. They use no points. Codes are made on the website.
class OffersScreen extends StatefulWidget {
  const OffersScreen({super.key, required this.superAdmin, this.title = const TabTitle('My offers')});

  final Widget title;

  /// A Super Admin has all elements, so every active code is for them.
  final bool superAdmin;

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  List<Offer>? _offers;
  Set<String> _redeemed = {};
  String? _problem;
  bool _started = false;

  /// True while redeeming. One at a time, so a double tap can't ask twice.
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final club = AppScope.clubOf(context);
    try {
      final offers = club.offers();
      final redeemed = club.myRedemptions();
      final profile = club.myProfile();
      await Future.wait<Object?>([offers, redeemed, profile]);
      final (list, used, element) = (await offers, await redeemed, (await profile).element);
      if (!mounted) return;
      setState(() {
        _offers = [for (final o in list) if (o.isFor(element, superAdmin: widget.superAdmin)) o];
        // Adds rather than replaces: an answer from just before a Redeem must not undo it.
        _redeemed = {..._redeemed, ...used};
      });
    } on ClubError catch (e) {
      if (!mounted) return;
      setState(() => _problem = e.message);
      if (_offers != null) showMessage(context, e.message);
    }
  }

  void _retry() {
    setState(() => _problem = null);
    _load();
  }

  Future<void> _redeem(Offer o) async {
    if (_busy) return;
    setState(() => _busy = true);
    String text;
    var done = false;
    try {
      await AppScope.clubOf(context).redeem(o.id);
      done = true;
      text = 'Redeemed ${o.code}! Show this code at checkout.';
    } on ClubError catch (e) {
      text = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (done) _redeemed = {..._redeemed, o.id};
    });
    showMessage(context, text);
    // A dropped connection can hide that it worked, so ask again what is redeemed.
    if (!done) _reloadRedeemed();
  }

  Future<void> _reloadRedeemed() async {
    try {
      final used = await AppScope.clubOf(context).myRedemptions();
      if (mounted) setState(() => _redeemed = {..._redeemed, ...used});
    } on ClubError {
      // The message about the redeem itself is already on screen.
    }
  }

  @override
  Widget build(BuildContext context) => LoadView(
        ready: _offers != null,
        problem: _problem,
        onRetry: _retry,
        builder: (context) => RefreshIndicator(
          onRefresh: _load,
          edgeOffset: MediaQuery.paddingOf(context).top,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: tabPadding(context),
            children: [
              widget.title,
              if (_offers!.isEmpty) const SoftCard(child: Text('No offers for your element right now.')),
              for (final o in _offers!)
                OfferTicket(o, used: _redeemed.contains(o.id), onRedeem: _busy ? null : () => _redeem(o)),
            ],
          ),
        ),
      );
}

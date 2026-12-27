import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../access.dart';
import '../app_scope.dart';
import '../bottom_bar.dart';
import '../chat/chat_hub.dart';
import '../format.dart';
import '../member_data.dart';
import '../qr_payload.dart';
import '../widgets.dart';
import 'admin_screen.dart';
import 'business_screen.dart';
import 'chat_list_screen.dart';
import 'chat_members_screen.dart';
import 'chat_report_screen.dart';
import 'chat_screen.dart';
import 'chat_settings_screen.dart';
import 'card_design_screen.dart';
import 'companies_screen.dart';
import 'confirm_screen.dart';
import 'counter_screen.dart';
import 'display_name_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'me_screen.dart';
import 'my_companies_screen.dart';
import 'new_password_screen.dart';
import 'news_screen.dart';
import 'offers_screen.dart';
import 'pin_screen.dart';
import 'receive_screen.dart';
import 'rewards_screen.dart';
import 'scan_screen.dart';
import 'send_screen.dart';
import 'top_up_choices.dart';
import 'top_up_screen.dart';
import 'two_step_screen.dart';
import 'update_screen.dart';

/// The app after login: tabs over the bottom bar. In chat the bar is chat's own, until Home (docs/chat-menu.md). Only the chosen tab exists, so the camera
/// is on only while Scan is chosen. Steps nobody should leave halfway by accident (codes, PIN,
/// confirming) open above all this, without the bar.
class ShellScreen extends StatefulWidget {
  const ShellScreen({
    super.key,
    required this.signOut,
    required this.signOutEverywhere,
    required this.changePassword,
    required this.verifyCode,
    required this.takeTypedPassword,
    required this.routes,
    this.scanner,
  });

  final Future<void> Function() signOut;

  /// Ends the member's other logins too. Throws when the server can't be reached.
  final Future<void> Function() signOutEverywhere;
  final Future<String?> Function(String current, String next) changePassword;

  /// Checks the 6 digits of two-step login. Returns what went wrong, or null.
  final Future<String?> Function(String code) verifyCode;

  /// The password typed at login, once. Null when the app was already logged in.
  final String? Function() takeTypedPassword;

  /// Tells the shell when it is on top again.
  final RouteObserver<PageRoute<dynamic>> routes;

  /// Tests pass their own stand-in for the camera.
  final ScannerBuilder? scanner;

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> with RouteAware {
  MemberData? _data;
  ChatHub? _listened;
  BarItem _tab = BarItem.home;

  /// Runs for a moment after the bar changed: the second tap of a double tap on Home would land on Me.
  Timer? _newBar;

  /// Only kept while the member still has to replace it.
  String? _temporary;

  /// Staff chose "Not now" when their code was asked.
  bool _codeLater = false;

  /// They chose to go on with a version that the club calls too old. Asked again at the next start.
  bool _updateLater = false;

  /// Kept here and not in Admin, so leaving Admin after a lost answer doesn't make the retry a second top-up.
  final _adjustKeys = RequestKeys();

  /// The same for swapping points.
  final _swapKeys = RequestKeys();

  /// Which part of the Offers tab shows, when both are there: swapping points, or the promo codes.
  bool _codes = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _data ??= MemberData(AppScope.apiOf(context), AppScope.clubOf(context), AppScope.rewardsOf(context), AppScope.introductionsOf(context))
      ..addListener(_checkPassword)
      ..addListener(_checkChat)
      ..refresh();
    if (_listened == null) (_listened = _chat)?.addListener(_openTapped);
    _chat?.startOld();
    widget.routes.subscribe(this, ModalRoute.of(context)! as PageRoute<dynamic>);
  }

  @override
  void didPopNext() => _data!.refresh();

  @override
  void dispose() {
    widget.routes.unsubscribe(this);
    _newBar?.cancel();
    _data?.dispose();
    _listened?.removeListener(_openTapped);
    super.dispose();
  }

  void _checkPassword() {
    if (!_data!.profileAsked) return;
    final typed = widget.takeTypedPassword();
    _temporary = _data!.mustChangePassword ? typed ?? _temporary : null;
  }

  ChatHub? get _chat => context.getInheritedWidgetOfExactType<AppScope>()!.chat;

  /// Opens chat as soon as the server says that this member has it, and closes it when the club turns it off.
  void _checkChat() {
    final a = _data!.access;
    if (a == null || _chat == null) return;
    _chat!.rights = a.chatRights;
    if (a.hasChat && !_data!.mustChangePassword) {
      _chat!.start();
    } else {
      _chat!.stop();
      if (_tab.ofChat) _show(BarItem.home);
    }
  }

  /// "New message" was tapped: its chat opens on top of what is there, so that nothing half done is lost.
  void _openTapped() {
    if (_listened!.alerts.tapped == null || !_showsChat || !_listened!.understood) return;
    final group = _listened!.alerts.take((g) => _listened!.store?.group(g) != null);
    if (group != null && !_listened!.showing.contains(group)) Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatScreen(group)));
  }

  /// Without an answer from the server: when there are chats on this phone to read.
  bool get _showsChat => _chat != null && (_data!.access?.hasChat ?? _chat!.sync != null);

  void _show(BarItem tab) => setState(() {
        if (tab.ofChat != _tab.ofChat) {
          _newBar?.cancel();
          _newBar = Timer(const Duration(milliseconds: 300), () {});
        }
        _tab = tab;
      });

  /// Chat's own bar. What the club or the role takes away goes from it, also without a connection: the phone remembers it.
  List<BarItem> get _chatBar => BarItem.inChat(members: _chat?.mayWriteToOne ?? false, report: _chat?.handlesReports ?? false);

  /// The tab that shows: somebody who stands on a tab of chat that has just gone sees their chats.
  BarItem get _shown => !_tab.ofChat || _chatBar.contains(_tab) ? _tab : BarItem.chat;

  void _tapped(BarItem item) {
    if (_newBar?.isActive != true) _show(item);
  }

  void _showOffers({required bool codes}) {
    _codes = codes;
    _show(BarItem.offers);
  }

  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  /// Opens a screen only when nothing blocks it; otherwise says why.
  void _openIf(String? blocked, Widget Function() screen) {
    if (blocked != null) {
      showMessage(context, blocked);
    } else {
      _open(screen());
    }
  }

  void _pin(Access a) => _openIf(a.pinBlocked, () => const PinScreen());
  void _news(Access a) => _openIf(a.newsBlocked, () => const NewsScreen());
  void _companies(Access a) => _open(CompaniesScreen(canAsk: a.hasIntroductions));

  /// Opens on what waits: the deals, when only those do.
  void _business(MemberData d, Access a) => _open(BusinessScreen(
      deals: d.business.introductions == 0 && d.business.deals > 0 || !a.hasIntroductions && a.hasDeals && d.business.introductions == 0, byCompany: a.hasCompanies));
  void _history() => _open(const HistoryScreen());
  void _admin(Access a) => _open(AdminScreen(superAdmin: a.isSuperAdmin, perms: a.perms, keys: _adjustKeys));

  /// Leaves the Scan tab at once, so the camera goes off and the same code can't be read twice.
  void _onCode(String code) {
    _show(BarItem.home);
    final reward = parseRewardQr(code);
    _open(reward == null ? ConfirmScreen(code: code) : CounterScreen(code: reward));
  }

  /// After a top-up: close what is above the shell and show the new balance on Home.
  void _toppedUp() {
    Navigator.of(context).popUntil((r) => r.isFirst);
    _show(BarItem.home);
  }

  Future<void> _send(Access a) async {
    if (a.sendBlocked == null && !await _hasPin(a)) return;
    if (mounted) _openIf(a.sendBlocked, () => SendScreen(me: a.me));
  }

  Future<void> _choose(Access a, TopUpChoice choice) async {
    // Both ways of topping up a member end with the admin's PIN, so ask for it before they start.
    final needsPin = choice == TopUpChoice.scanMember || choice == TopUpChoice.chooseMember;
    if (needsPin && !await _hasPin(a)) return;
    if (!mounted) return;
    switch (choice) {
      case TopUpChoice.scanMember:
        _show(BarItem.scan);
      case TopUpChoice.chooseMember:
        _admin(a);
      case TopUpChoice.askStock:
        _openIf(a.blocked, () => const ReceiveScreen(stock: true));
      case TopUpChoice.myOwn:
        _openIf(a.blocked, () => TopUpScreen(me: a.me, onDone: _toppedUp));
    }
  }

  /// True when the PIN is set. If not, offers to set it now.
  Future<bool> _hasPin(Access a) async {
    if (a.pinSet) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set your points PIN first'),
        content: const Text('You need a 6-digit points PIN to send, pay or top up a member.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Set PIN')),
        ],
      ),
    );
    if (go == true && mounted) _pin(a);
    return false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _data!,
        builder: (context, _) => _asksCode
            ? TwoStepScreen(
                verify: widget.verifyCode,
                recover: _data!.recoverTwoStep,
                onDone: _data!.codeTyped,
                onRecovered: _recovered,
                onLater: _data!.mustChangePassword ? null : () => setState(() => _codeLater = true),
                signOut: widget.signOut)
            : _data!.mustChangePassword
            ? NewPasswordScreen(
                temporary: _temporary, change: widget.changePassword, onDone: _data!.passwordChanged, signOut: widget.signOut)
            : _data!.appNews.tooOld && !_updateLater
            ? UpdateScreen(news: _data!.appNews, onLater: () => setState(() => _updateLater = true))
            : _shell(_data!),
      );

  bool get _asksCode => _data!.twoStep?.asks(mustChangePassword: _data!.mustChangePassword, later: _codeLater) ?? false;

  void _recovered() {
    showMessage(context, 'Your old phone is removed. Set up the new one on the website, under Profile.');
    _data!.refresh();
  }

  Widget _shell(MemberData data) {
    return PopScope(
      canPop: _tab == BarItem.home,
      onPopInvokedWithResult: (didPop, _) {
        // From another tab of chat to the chats, and from there Home.
        if (!didPop) _show(_shown.ofChat && _shown != BarItem.chat ? BarItem.chat : BarItem.home);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          extendBody: true,
          body: ListenableBuilder(
            listenable: Listenable.merge([data, _chat]),
            builder: (context, _) => LoadView(
              // Chats are on the phone, so they open without a connection too.
              ready: _tab.ofChat && _showsChat || data.access != null && data.profileAsked,
              problem: data.problem,
              onRetry: data.refresh,
              extra: TextButton(onPressed: widget.signOut, child: const Text('Log out')),
              // The camera fills the screen; everything else stays clear of the clock while scrolling.
              builder: (_) => SafeArea(
                top: _tab != BarItem.scan,
                bottom: false,
                child: switch (_shown) {
                  BarItem.chat => const ChatListScreen(),
                  BarItem.members => const ChatMembersTab(),
                  BarItem.chatSettings => const ChatSettingsTab(),
                  // Asks again when the number of open reports changes.
                  BarItem.report => ChatReportsTab(key: ValueKey(_chat?.reports)),
                  _ => _body(data, data.access!),
                },
              ),
            ),
          ),
          bottomNavigationBar: ListenableBuilder(
            listenable: Listenable.merge([data, _chat]),
            builder: (context, _) {
              final noOffers = data.access?.hasOffers == false && !data.showsRewards;
              return BottomBar(
                items: !_showsChat ? BarItem.plain : _tab.ofChat ? _chatBar : BarItem.withChat,
                current: _shown,
                historyForOffers: noOffers,
                unread: _chat?.unread ?? 0,
                reports: _chat?.reports ?? 0,
                onTap: (item) => noOffers && item == BarItem.offers ? _history() : _tapped(item),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _body(MemberData data, Access a) => switch (_tab) {
        BarItem.topUp when a.isAdmin => TopUpChoices(access: a, onChosen: (c) => _choose(a, c)),
        BarItem.topUp when a.blocked != null => BlockedTab('Top up', a.blocked!),
        BarItem.topUp => TabList(children: [const TabTitle('Top up'), TopUpForm(me: a.me, onDone: _toppedUp)]),
        // A reward can be confirmed while points can't move.
        BarItem.scan when a.blocked != null && !data.rewards.counter => BlockedTab('Scan a code', a.blocked!),
        BarItem.scan => ScanScreen(onCode: _onCode, scanner: widget.scanner),
        BarItem.home => HomeScreen(
            access: a,
            data: data,
            onSend: () => _send(a),
            onReceive: () => _openIf(a.blocked, () => const ReceiveScreen()),
            onNews: () => _news(a),
            onOffers: () => _showOffers(codes: true),
            onRewards: () => _showOffers(codes: false),
            onCompanies: () => _companies(a),
            onBusiness: () => _business(data, a),
            onHistory: _history,
            onSetPin: () => _pin(a),
            onTopUp: _showsChat ? () => _show(BarItem.topUp) : null,
          ),
        // Drawn above, because it needs no answer from the server.
        BarItem.chat || BarItem.members || BarItem.chatSettings || BarItem.report => const SizedBox(),
        BarItem.offers when data.showsRewards && !(_codes && a.hasOffers) => RewardsScreen(
            title: _offersTitle(a, 'Use points'), keys: _swapKeys, pinSet: a.pinSet, onSetPin: () => _pin(a)),
        BarItem.offers when a.offersBlocked != null => BlockedTab('My offers', a.offersBlocked!),
        BarItem.offers => OffersScreen(superAdmin: a.isSuperAdmin, title: _offersTitle(a, 'My offers', rewards: data.showsRewards)),
        BarItem.me => MeScreen(
            access: a,
            data: data,
            onDisplayName: () => _open(DisplayNameScreen(data: data)),
            onCardDesign: () => _open(CardDesignScreen(data: data)),
            onOffers: () => _showOffers(codes: true),
            onRewards: () => _showOffers(codes: false),
            onCounter: () => _open(const CounterScreen()),
            onPin: () => _pin(a),
            onHistory: _history,
            onNews: () => _news(a),
            onCompanies: () => _companies(a),
            onBusiness: () => _business(data, a),
            onMyCompanies: () => _open(const MyCompaniesScreen()),
            onAdmin: () => _admin(a),
            onTypeCode: () => setState(() => _codeLater = false),
            chat: _chat,
            signOut: widget.signOut,
            signOutEverywhere: widget.signOutEverywhere,
          ),
      };

  /// The title of the Offers tab. With both kinds of offers there, it lets the member choose.
  Widget _offersTitle(Access a, String only, {bool rewards = true}) => !rewards || !a.hasOffers
      ? TabTitle(only)
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const TabTitle('Offers'),
          SegmentedButton<bool>(
            key: const Key('offer-part'),
            segments: const [
              ButtonSegment(value: false, label: Text('Use points')),
              ButtonSegment(value: true, label: Text('My offers')),
            ],
            selected: {_codes},
            showSelectedIcon: false,
            onSelectionChanged: (v) => _showOffers(codes: v.first),
          ),
          const SizedBox(height: 14),
          if (_codes)
            const Padding(padding: EdgeInsets.fromLTRB(2, 0, 2, 14), child: Text('Codes for your element. They use no points.')),
        ]);
}

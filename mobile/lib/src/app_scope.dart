import 'package:material_ui/material_ui.dart';

import 'chat/chat_hub.dart';
import 'club_api.dart';
import 'companies_api.dart';
import 'format.dart';
import 'introductions_api.dart';
import 'points_api.dart';
import 'rewards_api.dart';

/// Hands the points, club, companies, rewards and introductions APIs to every screen, so tests can use fake ones.
class AppScope extends InheritedNotifier<ValueNotifier<bool>> {
  const AppScope({super.key, required this.api, this.club, this.companies, this.rewards, this.introductions, this.chat, ValueNotifier<bool>? balanceHidden, required super.child})
      : super(notifier: balanceHidden);

  final PointsApi api;

  /// Only null in tests of screens that don't use it.
  final ClubApi? club;
  final CompaniesApi? companies;
  final RewardsApi? rewards;
  final IntroductionsApi? introductions;
  final ChatHub? chat;

  static AppScope _of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  static PointsApi apiOf(BuildContext context) => _of(context).api;
  static ClubApi clubOf(BuildContext context) => _of(context).club!;
  static CompaniesApi companiesOf(BuildContext context) => _of(context).companies!;
  static RewardsApi rewardsOf(BuildContext context) => _of(context).rewards!;
  static IntroductionsApi introductionsOf(BuildContext context) => _of(context).introductions!;

  static ChatHub chatOf(BuildContext context) => _of(context).chat!;

  /// True while the member keeps their balance hidden (the eye on the Earth Card).
  static bool balanceHiddenOf(BuildContext context) => _of(context).notifier?.value ?? false;
  static void toggleBalance(BuildContext context) {
    final hidden = _of(context).notifier;
    if (hidden != null) hidden.value = !hidden.value;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      api != oldWidget.api ||
      club != oldWidget.club ||
      companies != oldWidget.companies ||
      rewards != oldWidget.rewards ||
      introductions != oldWidget.introductions ||
      chat != oldWidget.chat ||
      super.updateShouldNotify(oldWidget);
}

/// The member's own balance as text, or dots while it is hidden. Every screen that shows a balance
/// uses this, so hiding it on the card hides it everywhere.
String balanceText(BuildContext context, num value) =>
    AppScope.balanceHiddenOf(context) ? hiddenBalance : formatPoints(value);

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// A 6-digit PIN box: digits only, hidden.
class PinField extends StatelessWidget {
  const PinField({super.key, required this.controller, this.label = 'Points PIN', this.enabled = true, this.onSubmitted});

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      enabled: enabled,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: 6,
      autofillHints: const [],
      enableSuggestions: false,
      autocorrect: false,
      decoration: InputDecoration(labelText: label, counterText: ''),
      onSubmitted: onSubmitted,
    );
  }
}

import 'package:material_ui/material_ui.dart';

import 'points_api.dart';

/// Hands the points API to every screen, so tests can use a fake one.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.api, required super.child});

  final PointsApi api;

  static PointsApi apiOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.api;

  @override
  bool updateShouldNotify(AppScope oldWidget) => api != oldWidget.api;
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// A 6-digit PIN box: digits only, hidden.
class PinField extends StatelessWidget {
  const PinField({super.key, required this.controller, this.label = 'Points PIN', this.onSubmitted});

  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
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

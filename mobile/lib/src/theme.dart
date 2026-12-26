import 'package:material_ui/material_ui.dart';

/// The club's colours, from docs/brand/colours.md. Add a colour there first, never only here.
abstract final class AppColors {
  static const skyTop = Color(0xFF0A3C96);
  static const skyBottom = Color(0xFF50A0EB);
  static const page = Color(0xFFEEF6FF); // brand-50
  static const pale = Color(0xFFD9EAFF); // brand-100
  static const blue = Color(0xFF1D5FD6); // brand-600
  static const navy = Color(0xFF10294F); // brand-900
  static const cloudShade = Color(0xFFCDE1F5);
  static const land = Color(0xFF3FB873); // only for the Earth's land
  static const gold = Color(0xFFFFC83D);
  static const red = Color(0xFFB83238); // the heart's dark edge: readable as text on white

  /// Small grey-looking writing: navy, thinned. 5.5 to 1 or better on white and on [page].
  static const mute = Color(0xC010294F);
  static const line = Color(0x2910294F);

  /// The round picture of a chat group: Sky top, the deep shades of Wood, Earth and Water, and the heart's dark edge.
  /// White keeps 5.6 to 1 or better on each. The number is saved on the server, so never change the order.
  static const groups = [skyTop, Color(0xFF297347), Color(0xFF815326), red, Color(0xFF1E5A91)];
  static const groupNames = ['Blue', 'Green', 'Brown', 'Red', 'Sea blue'];

  /// White text keeps 5.6 to 1 or better on it.
  static const ticketGradient =
      LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [skyTop, blue]);

  static const cardShadow = [BoxShadow(color: Color(0x990A3C96), blurRadius: 26, spreadRadius: -14, offset: Offset(0, 12))];
  static const softShadow = [BoxShadow(color: Color(0x2E10294F), blurRadius: 18, spreadRadius: -8, offset: Offset(0, 6))];
}

/// Digits that all have the same width, so amounts line up and don't jump.
const tabular = [FontFeature.tabularFigures()];

/// The phone's own fonts for Chinese, named so a phone set to Japanese doesn't draw the characters its way.
const chineseFonts = ['Noto Sans SC', 'Noto Sans CJK SC', 'PingFang SC'];

ThemeData buildTheme() {
  const scheme = ColorScheme.light(
    primary: AppColors.blue,
    onPrimary: Colors.white,
    primaryContainer: AppColors.pale,
    onPrimaryContainer: AppColors.skyTop,
    secondary: AppColors.navy,
    onSecondary: Colors.white,
    secondaryContainer: AppColors.pale,
    onSecondaryContainer: AppColors.skyTop,
    tertiary: AppColors.gold,
    onTertiary: AppColors.navy,
    surface: Colors.white,
    onSurface: AppColors.navy,
    onSurfaceVariant: AppColors.mute,
    surfaceContainerHighest: AppColors.pale,
    outline: AppColors.mute,
    outlineVariant: AppColors.line,
    error: AppColors.red,
    onError: Colors.white,
    inverseSurface: AppColors.navy,
    onInverseSurface: Colors.white,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.page,
    fontFamilyFallback: chineseFonts,
  );
  final text = base.textTheme.apply(bodyColor: AppColors.navy, displayColor: AppColors.navy);
  final buttonText = text.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w800);
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
  OutlineInputBorder box(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: color, width: width));

  return base.copyWith(
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.page,
      foregroundColor: AppColors.navy,
      centerTitle: false,
      titleTextStyle: text.titleLarge!.copyWith(fontSize: 18, fontWeight: FontWeight.w800),
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: AppColors.softShadow),
        child: SizedBox.square(dimension: 40, child: Icon(Icons.chevron_left, size: 26, color: AppColors.navy)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 52), shape: buttonShape, textStyle: buttonText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: buttonShape,
        textStyle: buttonText,
        backgroundColor: Colors.white,
        side: const BorderSide(color: AppColors.line),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: buttonText.copyWith(fontSize: 14),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: text.bodyLarge!.copyWith(color: AppColors.mute),
      border: box(AppColors.line),
      enabledBorder: box(AppColors.line),
      focusedBorder: box(AppColors.blue, 2),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.navy,
      contentTextStyle: text.bodyMedium!.copyWith(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: AppColors.blue,
      unselectedLabelColor: AppColors.mute,
      indicatorColor: AppColors.blue,
      dividerColor: AppColors.line,
      labelStyle: text.titleSmall!.copyWith(fontWeight: FontWeight.w700),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line, space: 1),
  );
}

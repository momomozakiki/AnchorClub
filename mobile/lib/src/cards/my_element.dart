import 'package:material_ui/material_ui.dart';

import '../element.dart';
import '../theme.dart';
import 'card_look.dart';

/// The member's element: its colour from the element coins (docs/brand/colours.md), and its character behind.
CardLook myElement(ClubElement? element) {
  final e = element!; // cardDesignOf never picks this design without one
  final (top, low, mark) = switch (e) {
    ClubElement.gold => (const Color(0xFFF5EFD1), const Color(0xFFC69C30), const Color(0x59FFFFFF)),
    ClubElement.wood => (const Color(0xFF297347), const Color(0xFF10361D), const Color(0x1CCDE9D8)),
    ClubElement.water => (const Color(0xFF1E5A91), const Color(0xFF0F2B49), const Color(0x1CCCE2F1)),
    ClubElement.fire => (const Color(0xFFB82526), const Color(0xFF581010), const Color(0x1CFAD5CD)),
    ClubElement.earth => (const Color(0xFF815326), const Color(0xFF41240E), const Color(0x1CEAD8C6)),
  };
  final background = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, low]);
  final art = CardArt((canvas) => _character(canvas, e.character, mark));
  // Gold is the only light one, so its writing is navy.
  if (e == ClubElement.gold) {
    return CardLook(
      background: background,
      art: art,
      text: AppColors.navy,
      footText: AppColors.navy,
      button: const Color(0x8CFFFFFF),
      buttonText: AppColors.navy,
      pill: const Color(0x8CFFFFFF),
      pillText: AppColors.navy,
    );
  }
  const shade = Color(0x40000000);
  return CardLook(background: background, art: art, button: shade, pill: shade);
}

void _character(Canvas canvas, String character, Color color) {
  final painter = TextPainter(
    text: TextSpan(
      text: character,
      style: TextStyle(
        fontSize: 470,
        height: 1,
        fontWeight: FontWeight.w700,
        fontFamily: chineseFonts.first,
        fontFamilyFallback: chineseFonts,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
    locale: const Locale('zh'),
  )..layout();
  painter.paint(canvas, Offset(640 - painter.width / 2, 40));
  painter.dispose();
}

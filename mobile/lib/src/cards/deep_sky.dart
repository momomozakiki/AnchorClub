import 'package:material_ui/material_ui.dart';

import '../element.dart';
import '../theme.dart';
import 'card_look.dart';

/// Navy to club blue, with the fine lines of a globe.
CardLook deepSky(ClubElement? _) => const CardLook(
      background: LinearGradient(
        begin: Alignment(-.5, -1),
        end: Alignment(.5, 1),
        colors: [AppColors.navy, AppColors.skyTop, AppColors.blue],
        stops: [0, .55, 1],
      ),
      art: CardArt(_globe),
    );

void _globe(Canvas canvas) {
  const middle = Offset(700, 250);
  // One path, so the lines don't get brighter where they cross.
  final path = Path();
  for (final half in [300.0, 215.0, 110.0]) {
    path.addOval(Rect.fromCenter(center: middle, width: half * 2, height: 600));
  }
  path
    ..moveTo(700, -50)
    ..lineTo(700, 550)
    ..moveTo(400, 250)
    ..lineTo(1000, 250)
    ..moveTo(432, 115)
    ..quadraticBezierTo(700, 165, 968, 115)
    ..moveTo(432, 385)
    ..quadraticBezierTo(700, 335, 968, 385);
  canvas.drawPath(path, line(const Color(0x1FFFFFFF), 3));
}

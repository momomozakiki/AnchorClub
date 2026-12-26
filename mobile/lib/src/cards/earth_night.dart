import 'package:flutter/painting.dart';

import '../element.dart';
import '../theme.dart';
import 'card_look.dart';

/// Dark navy, with the curve of the Earth glowing above the name.
CardLook earthNight(ClubElement? _) => const CardLook(
      background: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.navy, AppColors.navy, AppColors.skyTop],
        stops: [0, .6, 1],
      ),
      art: CardArt(_stars),
      foot: CardArt(_horizon),
      gap: .1,
      button: Color(0x26FFFFFF),
      pill: Color(0x26FFFFFF),
    );

void _stars(Canvas canvas) {
  final white = Paint()..color = const Color(0x8CFFFFFF);
  for (final (x, y, r) in [(520.0, 60.0, 3.0), (610.0, 130.0, 2.0), (655.0, 70.0, 2.5), (590.0, 35.0, 2.0), (470.0, 118.0, 2.0)]) {
    canvas.drawCircle(Offset(x, y), r, white);
  }
}

void _horizon(Canvas canvas) {
  canvas.translate(0, -352);
  final edge = Path()
    ..moveTo(-20, 334)
    ..quadraticBezierTo(428, 266, 876, 334);
  canvas.drawPath(edge, line(AppColors.skyBottom.withValues(alpha: .16), 40));
  canvas.drawPath(edge, line(AppColors.skyBottom.withValues(alpha: .32), 18));

  const sea = Rect.fromLTRB(0, 300, 856, 400);
  canvas.drawPath(
    Path.from(edge)
      ..lineTo(876, 1200)
      ..lineTo(-20, 1200)
      ..close(),
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.blue, AppColors.skyTop, AppColors.navy],
        stops: [0, .45, 1],
      ).createShader(sea),
  );
  const coast = Rect.fromLTRB(0, 304, 856, 346);
  canvas.drawPath(
    Path()
      ..moveTo(520, 310)
      ..cubicTo(560, 302, 610, 304, 640, 312)
      ..cubicTo(628, 326, 604, 320, 596, 332)
      ..cubicTo(580, 346, 560, 340, 552, 346)
      ..lineTo(528, 330)
      ..cubicTo(540, 322, 516, 316, 520, 310)
      ..close()
      ..moveTo(680, 316)
      ..cubicTo(704, 310, 736, 316, 748, 326)
      ..cubicTo(728, 338, 690, 336, 680, 316)
      ..close(),
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.land, AppColors.land.withValues(alpha: 0)],
      ).createShader(coast),
  );
  canvas.drawPath(edge, line(AppColors.skyBottom, 5));
}

import 'package:material_ui/material_ui.dart';

import '../element.dart';
import '../theme.dart';
import 'card_look.dart';

/// The club sky with a soft sun, one cloud and faint clouds along the bottom.
CardLook openSky(ClubElement? _) => const CardLook(
      background: AppColors.ticketGradient,
      art: CardArt(_sky),
      foot: CardArt(_faintClouds),
      button: Color(0xCC10294F),
      pill: Color(0xCC10294F),
    );

void _sky(Canvas canvas) {
  const sun = Offset(790, 40);
  final glow = Rect.fromCircle(center: sun, radius: 210);
  canvas.drawCircle(
    sun,
    210,
    Paint()
      ..shader = const RadialGradient(colors: [Color(0xE6FFFAE6), Color(0x00FFFAE6)]).createShader(glow),
  );
  // Beside the title, where there is never any writing: white words can't be read on a white cloud.
  canvas.translate(-110, -152);
  canvas.drawPath(
    Path()
      ..moveTo(560, 292)
      ..cubicTo(528, 292, 524, 248, 560, 244)
      ..cubicTo(560, 204, 616, 190, 640, 220)
      ..cubicTo(660, 176, 736, 180, 746, 232)
      ..cubicTo(790, 220, 816, 280, 776, 292)
      ..close(),
    Paint()..color = AppColors.cloudShade,
  );
  canvas.drawPath(
    Path()
      ..moveTo(578, 292)
      ..cubicTo(556, 290, 556, 262, 586, 262)
      ..cubicTo(596, 234, 640, 232, 654, 254)
      ..cubicTo(678, 214, 732, 224, 734, 260)
      ..cubicTo(764, 254, 786, 278, 772, 292)
      ..close(),
    Paint()..color = Colors.white,
  );
}

void _faintClouds(Canvas canvas) {
  canvas.translate(0, -371);
  canvas.drawPath(
    Path()
      ..moveTo(0, 440)
      ..cubicTo(60, 394, 130, 400, 170, 432)
      ..cubicTo(210, 370, 320, 366, 360, 430)
      ..cubicTo(420, 404, 480, 414, 510, 446)
      ..cubicTo(560, 398, 650, 396, 690, 434)
      ..cubicTo(730, 376, 820, 380, 856, 420)
      ..lineTo(856, 1200)
      ..lineTo(0, 1200)
      ..close(),
    Paint()..color = const Color(0x0DFFFFFF),
  );
  canvas.drawPath(
    Path()
      ..moveTo(0, 500)
      ..cubicTo(50, 466, 120, 468, 160, 496)
      ..cubicTo(220, 456, 300, 462, 340, 500)
      ..cubicTo(420, 474, 500, 480, 540, 508)
      ..cubicTo(610, 462, 700, 466, 744, 498)
      ..cubicTo(780, 472, 830, 472, 856, 484)
      ..lineTo(856, 1200)
      ..lineTo(0, 1200)
      ..close(),
    Paint()..color = const Color(0x12FFFFFF),
  );
}

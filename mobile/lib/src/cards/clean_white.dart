import 'package:material_ui/material_ui.dart';

import '../element.dart';
import '../theme.dart';
import 'card_look.dart';

/// White, with a large blue anchor and a blue wave that carries the name.
CardLook cleanWhite(ClubElement? _) => const CardLook(
      background: LinearGradient(colors: [Colors.white, Colors.white]),
      art: CardArt(_anchor),
      foot: CardArt(_wave),
      gap: .1,
      balanceWidth: .62, // stops before the anchor
      text: AppColors.navy,
      button: AppColors.pale,
      buttonText: AppColors.navy,
      pill: AppColors.pale,
      pillText: AppColors.navy,
      border: AppColors.pale,
    );

/// The club's anchor from docs/design/app-redesign/logo-4.svg, in blue.
void _anchor(Canvas canvas) {
  canvas.translate(440, 84);
  canvas.scale(270 / 1024);
  final arms = line(AppColors.blue, 56)
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  canvas.drawPath(
    Path()
      ..moveTo(512, 430)
      ..lineTo(512, 826)
      ..moveTo(426, 470)
      ..lineTo(598, 470)
      ..moveTo(512, 826)
      ..cubicTo(436, 756, 256, 716, 256, 614)
      ..cubicTo(256, 566, 292, 540, 332, 540)
      ..cubicTo(374, 540, 400, 566, 402, 612)
      ..moveTo(512, 826)
      ..cubicTo(588, 756, 768, 716, 768, 614)
      ..cubicTo(768, 566, 732, 540, 692, 540)
      ..cubicTo(650, 540, 624, 566, 622, 612),
    arms,
  );
  final tips = Path()
    ..addPolygon(const [Offset(404, 690), Offset(354, 612), Offset(450, 608)], true)
    ..addPolygon(const [Offset(620, 690), Offset(574, 608), Offset(670, 612)], true);
  canvas.drawPath(tips, Paint()..color = AppColors.blue);
  canvas.drawPath(tips, line(AppColors.blue, 20)..strokeJoin = StrokeJoin.round);

  canvas.translate(42.4, 14.4);
  canvas.scale(.917);
  const middle = Offset(512, 312);
  final globe = Rect.fromCircle(center: middle, radius: 114);
  canvas.drawCircle(
    middle,
    114,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.skyBottom, AppColors.blue],
      ).createShader(globe),
  );
  canvas.save();
  canvas.clipPath(Path()..addOval(globe));
  canvas.drawPath(
    Path()
      ..moveTo(404, 250)
      ..cubicTo(438, 205, 500, 196, 540, 214)
      ..cubicTo(548, 240, 520, 252, 500, 262)
      ..cubicTo(490, 286, 512, 298, 492, 318)
      ..cubicTo(466, 330, 462, 300, 434, 300)
      ..cubicTo(414, 298, 396, 276, 404, 250)
      ..close()
      ..moveTo(528, 318)
      ..cubicTo(560, 298, 604, 310, 632, 336)
      ..cubicTo(622, 372, 596, 398, 566, 410)
      ..cubicTo(546, 396, 566, 372, 544, 360)
      ..cubicTo(526, 352, 512, 332, 528, 318)
      ..close()
      ..moveTo(578, 220)
      ..cubicTo(600, 226, 616, 246, 624, 268)
      ..cubicTo(604, 272, 576, 260, 578, 220)
      ..close(),
    Paint()..color = AppColors.land,
  );
  canvas.restore();
  canvas.drawCircle(middle, 124, line(AppColors.blue, 31));
}

void _wave(Canvas canvas) {
  canvas.translate(0, -350);
  canvas.drawPath(
    Path()
      ..moveTo(0, 312)
      ..cubicTo(150, 268, 300, 338, 480, 318)
      ..cubicTo(660, 298, 740, 262, 856, 286)
      ..lineTo(856, 1200)
      ..lineTo(0, 1200)
      ..close(),
    Paint()..color = AppColors.pale,
  );
  canvas.drawPath(
    Path()
      ..moveTo(0, 334)
      ..cubicTo(160, 300, 320, 350, 500, 336)
      ..cubicTo(680, 322, 750, 300, 856, 314)
      ..lineTo(856, 1200)
      ..lineTo(0, 1200)
      ..close(),
    Paint()..color = AppColors.blue,
  );
}

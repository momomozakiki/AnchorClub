import 'package:material_ui/material_ui.dart';

import '../element.dart';

/// One card design. The parts of the card (logo, coin, balance, name, ID) are the same on all of them;
/// a design only brings its background and colours.
class CardDesign {
  const CardDesign({required this.id, required this.label, required this.look, this.needsElement = false});

  /// As stored in profiles.card_design.
  final String id;
  final String label;
  final CardLook Function(ClubElement? element) look;

  /// Only for someone who has an element.
  final bool needsElement;
}

/// How a design looks. White writing on a dark background unless it says otherwise.
class CardLook {
  const CardLook({
    required this.background,
    this.art,
    this.foot,
    this.gap = .03,
    this.balanceWidth = 1,
    this.text = Colors.white,
    this.footText = Colors.white,
    this.button = const Color(0x7310294F),
    this.buttonText = Colors.white,
    this.pill = const Color(0x7310294F),
    this.pillText = Colors.white,
    this.border,
  });

  final Gradient background;

  /// Drawn from the top left corner.
  final CardArt? art;

  /// Drawn from the top of the name, down to the bottom edge, so it stays behind the name and ID
  /// however tall they are. It may reach up into [gap].
  final CardArt? foot;

  /// Free room above the name, as a share of the card's width.
  final double gap;

  /// How much of its line the balance may use, for designs with a picture beside it.
  final double balanceWidth;

  final Color text;
  final Color footText;
  final Color button;
  final Color buttonText;
  final Color pill;
  final Color pillText;
  final Color? border;
}

typedef DrawArt = void Function(Canvas canvas);

/// Draws in the units of the design file, where the card is 856 wide.
class CardArt extends CustomPainter {
  const CardArt(this.draw);

  final DrawArt draw;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 856);
    draw(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CardArt oldDelegate) => oldDelegate.draw != draw;
}

Paint line(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

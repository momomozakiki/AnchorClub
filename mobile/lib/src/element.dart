import 'package:material_ui/material_ui.dart';

/// The five elements. A member's element is their membership tier; a Super Admin has none
/// (all codes are for them), as on the website (src/domain/membership.ts).
enum ClubElement {
  gold('Gold', '金'),
  wood('Wood', '木'),
  water('Water', '水'),
  fire('Fire', '火'),
  earth('Earth', '土');

  const ClubElement(this.label, this.character);
  final String label;
  final String character;

  /// Null for anything this version of the app doesn't know.
  static ClubElement? parse(Object? value) => values.asNameMap()[value];
}

/// The round coin of one element.
class ElementCoin extends StatelessWidget {
  const ElementCoin(this.element, {super.key, this.size = 40});

  final ClubElement element;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset('assets/elements/${element.name}.webp',
      width: size, height: size, semanticLabel: 'Element: ${element.label}');
}

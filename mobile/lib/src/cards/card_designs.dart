import '../element.dart';
import 'card_look.dart';
import 'clean_white.dart';
import 'deep_sky.dart';
import 'earth_night.dart';
import 'my_element.dart';
import 'open_sky.dart';

/// Every design a member can choose, the usual one first. To add one, draw it in its own file and
/// add a line here (the database has its own list of allowed names).
const cardDesigns = [
  CardDesign(id: 'deep_sky', label: 'Deep sky', look: deepSky),
  CardDesign(id: 'open_sky', label: 'Open sky', look: openSky),
  CardDesign(id: 'my_element', label: 'My element', look: myElement, needsElement: true),
  CardDesign(id: 'clean_white', label: 'Clean white', look: cleanWhite),
  CardDesign(id: 'earth_night', label: 'Earth at night', look: earthNight),
];

List<CardDesign> cardDesignsFor(ClubElement? element) =>
    [for (final d in cardDesigns) if (!d.needsElement || element != null) d];

/// The design with this name, or the usual one when it is unknown or can't be drawn for this person.
CardDesign cardDesignOf(String? id, ClubElement? element) =>
    cardDesignsFor(element).firstWhere((d) => d.id == id, orElse: () => cardDesigns.first);

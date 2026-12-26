const displayNameMax = 30;

const registeredNameNote = 'The name you joined with. Shown when points move.';

// The rules of set_display_name (supabase/migrations/016_member_card.sql), so most mistakes show while
// typing. The database checks again, and also looks for "Earth Card" written in look-alike letters.

final _spaces = RegExp('[ \u00a0\u1680\u2000-\u200a\u202f\u205f\u3000]+');

/// Characters nobody can see, or that turn text around. They also join some emoji, so those are refused.
final _hidden = RegExp('[\u0001-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e'
    '\u200b-\u200f\u2028-\u202e\u2060-\u206f\u3164\ufeff\uffa0\ufff9-\ufffb]');

final _reserved = RegExp(r'earth\s*card', caseSensitive: false);

/// What is saved: no spaces at the ends, single spaces inside. Empty means "use my registered name".
String cleanDisplayName(String text) {
  final one = text.replaceAll(_spaces, ' ');
  final start = one.startsWith(' ') ? 1 : 0;
  final end = one.endsWith(' ') && one.length > start ? one.length - 1 : one.length;
  return one.substring(start, end);
}

/// Its length as the database counts it: one per code point.
int displayNameLength(String text) => cleanDisplayName(text).runes.length;

/// Why this display name can't be used, or null.
String? displayNameProblem(String text) {
  final name = cleanDisplayName(text);
  if (displayNameLength(name) > displayNameMax) return 'Keep your display name to $displayNameMax characters.';
  if (_hidden.hasMatch(name)) return 'Please remove the hidden characters from your display name.';
  // Otherwise a name could pose as another member's Earth Card ID No.
  if (_reserved.hasMatch(name)) return 'Your display name can\'t contain "Earth Card".';
  return null;
}

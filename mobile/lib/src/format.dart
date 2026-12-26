import 'dart:math';

/// 1234567 -> "1,234,567".
String formatPoints(num value) {
  final negative = value < 0;
  final digits = value.abs().round().toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return negative ? '-$out' : out.toString();
}

/// Stands in for a balance the member keeps hidden.
const hiddenBalance = '••••';

/// Reads "1000", "1,000", "1.000" or "1 000" as 1000. Separators must
/// split the number into groups of three, so "1.5" or "1,00" is refused
/// rather than read as 15 or 100. Returns null for anything else.
int? parsePoints(String text) {
  final t = text.trim();
  final grouped = RegExp(r'^[0-9]{1,3}([ ,.])[0-9]{3}(\1[0-9]{3})*$');
  if (!RegExp(r'^[0-9]{1,15}$').hasMatch(t) && !grouped.hasMatch(t)) return null;
  final digits = t.replaceAll(RegExp(r'[ ,.]'), '');
  if (digits.length > 15) return null;
  return int.parse(digits);
}

/// 4 -> "00000004", the way Earth Card ID numbers are shown.
String formatMemberNo(num? no) => no == null ? '' : no.toInt().toString().padLeft(8, '0');

/// Time left as "9:05", or "0:00" once past.
String formatCountdown(Duration left) {
  if (left.isNegative) return '0:00';
  final minutes = left.inMinutes;
  final seconds = left.inSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

final Random _random = Random.secure();

/// A random version 4 UUID, used as a one-time key so a repeated tap
/// on a slow network never pays twice.
String newRequestKey() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// One request key per attempt. It is kept while the server may still have, or get, no saved answer
/// for it, so a retry can't move points twice (the server replays its saved answer). Every other
/// answer needs a new key, because the server also saves refusals.
class RequestKey {
  /// No final answer: the points may have moved.
  static const _unclear = {'network', 'in_progress'};

  /// Refused before the server looked at the key (or undone after an error in the database), so
  /// nothing was saved for it. An earlier try with the same key may still have worked.
  static const _notSaved = {'server', 'too_fast', 'not_signed_in', 'transfers_off', 'not_allowed'};

  /// Some calls answer these before looking at the key, others save them. After an unclear try the
  /// key is kept, or permission taken away and given back could turn a retry into a second top-up.
  static const _maybeSaved = {'not_admin', 'super_admin_only'};

  String _key = newRequestKey();
  String get value => _key;
  void renew() => _key = newRequestKey();

  /// True while a try with this key may have worked without us knowing.
  bool get unsure => _unsure;
  bool _unsure = false;

  /// Call with the server's error code (null when it worked).
  void after(String? error) {
    if (_unclear.contains(error)) {
      _unsure = true;
    } else if (!_notSaved.contains(error) && !(_unsure && _maybeSaved.contains(error))) {
      _unsure = false;
      renew();
    }
  }
}

/// A [RequestKey] for each set of details (who, what, how much, why), for forms that can be closed
/// and filled in again: the same details after a lost answer are a retry, not a second top-up.
/// The details must be exactly what the server compares, so never the PIN.
class RequestKeys {
  final _keys = <Object, RequestKey>{};

  RequestKey of(Object details) => _keys.putIfAbsent(details, RequestKey.new);
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "18 Dec 2026", as on the website.
String formatDate(DateTime t) => '${t.day} ${_months[t.month - 1]} ${t.year}';

/// "Today", "Yesterday" or the date.
String formatDay(DateTime t, {DateTime? now}) {
  final today = now ?? DateTime.now();
  // Counted in UTC, where every day has 24 hours, so a clock change can't shift it.
  final days = DateTime.utc(today.year, today.month, today.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  return switch (days) { 0 => 'Today', 1 => 'Yesterday', _ => formatDate(t) };
}

String formatTime(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

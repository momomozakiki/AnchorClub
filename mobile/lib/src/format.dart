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

/// One request key per attempt. Keep it only to retry after a network
/// failure (the server then replays its saved answer); take a new one after
/// any answer from the server, because the server also saves refusals.
class RequestKey {
  String _key = newRequestKey();
  String get value => _key;
  void renew() => _key = newRequestKey();

  /// Call with the server's error code (null when it worked).
  void after(String? error) {
    if (error != 'network') renew();
  }
}

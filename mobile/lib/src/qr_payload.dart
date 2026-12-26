/// AnchorClub points QR codes look like `ACPT1.<32 URL-safe characters>`.
///
/// The QR holds only a random one-time code. It never holds an amount or a
/// member ID: the app always asks the server what a code is, so changing a
/// QR can't change what happens.
const String qrPrefix = 'ACPT1.';

final RegExp _token = RegExp(r'^[A-Za-z0-9_-]{32}$');

/// Returns the full QR text if [raw] is an AnchorClub points code, else null.
String? parsePointsQr(String? raw) {
  if (raw == null) return null;
  final text = raw.trim();
  if (!text.startsWith(qrPrefix)) return null;
  final token = text.substring(qrPrefix.length);
  if (!_token.hasMatch(token)) return null;
  return text;
}

/// A reward's code for the counter is `ACRW1.` and the 8 characters printed under it.
const String _rewardPrefix = 'ACRW1.';
final RegExp _rewardCode = RegExp(r'^[2-9A-HJKMNP-Z]{8}$');

String rewardQr(String code) => '$_rewardPrefix$code';

/// The 8 characters when [raw] is a reward's code, else null.
String? parseRewardQr(String? raw) {
  final text = raw?.trim() ?? '';
  if (!text.startsWith(_rewardPrefix)) return null;
  final code = text.substring(_rewardPrefix.length);
  return _rewardCode.hasMatch(code) ? code : null;
}

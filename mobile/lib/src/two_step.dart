/// Two-step login for staff (database step 022): after the password, a code from an authenticator app on their phone.
/// Until then the server gives them what a member has; this only asks and explains.
/// Setting it up, recovery codes and phones are on the website.
class TwoStep {
  const TwoStep({required this.on, required this.setUp, required this.done, this.due});

  /// Null for members, and while the step isn't in the database yet.
  static TwoStep? parse(Object? r) => r is! Map || r['staff'] != true
      ? null
      : TwoStep(on: r['on'] == true, setUp: r['set_up'] == true, done: r['done'] == true, due: r['due'] as String?);

  final bool on;
  final bool setUp;
  final bool done;

  /// What their staff rights wait for: 'code', 'set_up' or null.
  final String? due;

  /// Whether the code is asked before the app opens. With a temporary password it comes before the new one, also while
  /// the club has turned the switch off: the login service takes a new password only after the code.
  bool asks({required bool mustChangePassword, required bool later}) =>
      mustChangePassword ? setUp && !done : due == 'code' && !later;

  TwoStep get typed => TwoStep(on: on, setUp: setUp, done: true);
}

/// The 6 digits as typed, or null when it can't be a code.
String? cleanCode(String typed) {
  final digits = typed.replaceAll(RegExp(r'\D'), '');
  return digits.length == 6 && !typed.contains(RegExp('[A-Za-z]')) ? digits : null;
}

/// A recovery code as typed, or null when it can't be one. The letters 0, O, 1, I and L are never in one.
String? cleanRecoveryCode(String typed) {
  final c = typed.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  return RegExp(r'^[2-9A-HJKMNP-Z]{8}$').hasMatch(c) ? '${c.substring(0, 4)}-${c.substring(4)}' : null;
}

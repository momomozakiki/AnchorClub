import 'package:local_auth/local_auth.dart';

/// The phone's own lock: fingerprint, face, or its PIN. Used to open the chats when the member turned that on.
class PhoneLock {
  const PhoneLock();

  /// Whether this phone has a lock at all. Null when it doesn't say.
  Future<bool?> get ready async {
    try {
      return await LocalAuthentication().isDeviceSupported();
    } catch (_) {
      return null;
    }
  }

  /// True when the phone's owner showed that it is them.
  Future<bool> open(String why) async {
    try {
      return await LocalAuthentication().authenticate(localizedReason: why, persistAcrossBackgrounding: true);
    } catch (_) {
      return false; // left, too many tries, no lock any more
    }
  }
}

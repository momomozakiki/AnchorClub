import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps the login in the phone's own key store (Android Keystore, iPhone Keychain).
///
/// Until 0.7.0 it was in the library's plain storage, where a copy of the app's files is a login. The first start
/// moves it over, so nobody has to log in again. If the key store doesn't work, the login lasts until the app is
/// closed: it is never written to plain storage.
class LoginStore extends LocalStorage {
  LoginStore(this.serverUrl, {this.box = _box});

  final String serverUrl;
  final FlutterSecureStorage box;

  // Its own part of the key store, so a reset there (Android can lose its keys) touches nothing else.
  static const _box = FlutterSecureStorage(
    aOptions: AndroidOptions(storageNamespace: 'login'),
    // Not in iPhone backups, and readable while the phone is locked again after its first unlock.
    iOptions: IOSOptions(accountName: 'login', accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  static const _name = 'session';
  static const _marker = 'login_in_key_store';

  /// Where supabase_flutter keeps it by default.
  String get plainKey => 'sb-${Uri.parse(serverUrl).host.split('.').first}-auth-token';

  String? _session;
  Future<void> _last = Future.value();

  @override
  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_marker) != true) {
      // An iPhone keeps this after the app is removed. A new install must not start logged in as somebody.
      await _quietly(() => box.delete(key: _name));
      await prefs.setBool(_marker, true);
    }
    final plain = prefs.getString(plainKey);
    if (plain != null) {
      await _quietly(() => box.write(key: _name, value: plain));
      _session = plain;
      await prefs.remove(plainKey);
    } else {
      _session = await _quietly<String?>(() => box.read(key: _name));
    }
  }

  @override
  Future<bool> hasAccessToken() async => _session != null;

  @override
  Future<String?> accessToken() async => _session;

  @override
  Future<void> persistSession(String persistSessionString) {
    _session = persistSessionString;
    return _inOrder(() => box.write(key: _name, value: persistSessionString));
  }

  @override
  Future<void> removePersistedSession() {
    _session = null;
    return _inOrder(() => box.delete(key: _name));
  }

  /// One after another, or an older login could be the one that stays.
  Future<void> _inOrder(Future<void> Function() act) => _last = _last.then((_) => _quietly(act));

  Future<T?> _quietly<T>(Future<T> Function() act) async {
    try {
      return await act();
    } catch (_) {
      return null; // no key store, or its keys are gone: the member logs in again
    }
  }
}

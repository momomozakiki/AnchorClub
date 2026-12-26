import 'dart:convert';
import 'dart:io';

import 'package:anchorclub_mobile/src/login_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const url = 'https://abcdefghijklmnopqrst.supabase.co';
const plain = 'sb-abcdefghijklmnopqrst-auth-token';

/// The phone's key store. [broken]: every call fails, as after Android lost its keys.
class FakeBox extends Fake implements FlutterSecureStorage {
  FakeBox([Map<String, String>? start]) : all = {...?start};
  final Map<String, String> all;
  bool broken = false;
  Duration firstWrite = Duration.zero;

  void _check() {
    if (broken) throw PlatformException(code: 'Exception', message: 'KeyStore');
  }

  @override
  Future<String?> read({required String key, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async {
    _check();
    return all[key];
  }

  @override
  Future<void> write({required String key, required String? value, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async {
    final wait = firstWrite;
    firstWrite = Duration.zero;
    await Future<void>.delayed(wait);
    _check();
    all[key] = value!;
  }

  @override
  Future<void> delete({required String key, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async {
    _check();
    all.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<LoginStore> open(FakeBox box) async {
    final s = LoginStore(url, box: box);
    await s.initialize();
    return s;
  }

  test('a login from an older app moves to the key store and leaves the plain storage', () async {
    SharedPreferences.setMockInitialValues({plain: 'old login', 'something': 1});
    final box = FakeBox();
    expect(await (await open(box)).accessToken(), 'old login');
    expect(box.all.values, ['old login']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(plain), isNull);
    expect(prefs.getInt('something'), 1);
    expect(await (await open(box)).accessToken(), 'old login', reason: 'the second start reads the key store');
  });

  test('a new login is kept, replaced and removed only in the key store', () async {
    SharedPreferences.setMockInitialValues({});
    final box = FakeBox();
    final s = await open(box);
    expect(await s.hasAccessToken(), isFalse);
    await s.persistSession('one');
    await s.persistSession('two');
    expect(await (await open(box)).accessToken(), 'two');
    await s.removePersistedSession();
    expect(box.all, isEmpty);
    expect(await s.hasAccessToken(), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(jsonEncode([for (final k in prefs.getKeys()) prefs.get(k)]), isNot(contains('two')));
  });

  test('a slow first save never wins from a later one', () async {
    SharedPreferences.setMockInitialValues({});
    final box = FakeBox()..firstWrite = const Duration(milliseconds: 30);
    final s = await open(box);
    await Future.wait([s.persistSession('first'), s.persistSession('second')]);
    expect(box.all.values, ['second']);
    box.firstWrite = const Duration(milliseconds: 30);
    await Future.wait([s.persistSession('third'), s.removePersistedSession()]);
    expect(box.all, isEmpty, reason: 'logged out while the last login was still being saved');
  });

  test('an iPhone keeps the key store after the app is removed: a new install starts logged out', () async {
    SharedPreferences.setMockInitialValues({});
    final box = FakeBox({'session': 'from before the app was removed'});
    expect(await (await open(box)).hasAccessToken(), isFalse);
    expect(box.all, isEmpty);
  });

  test('without a working key store the login lasts until the app closes, and is never written in plain', () async {
    SharedPreferences.setMockInitialValues({plain: 'old login'});
    final box = FakeBox()..broken = true;
    final s = await open(box);
    expect(await s.accessToken(), 'old login');
    await s.persistSession('new login');
    expect(await s.accessToken(), 'new login');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(plain), isNull);
    expect(await (await open(box)).hasAccessToken(), isFalse);
    box.broken = false;
    await s.persistSession('works again');
    expect(await (await open(box)).accessToken(), 'works again');
  });

  test('it looks where supabase_flutter kept the login', () {
    expect(LoginStore(url).plainKey, plain);
    final library = File(_packagePath('supabase_flutter')).readAsStringSync();
    expect(library, contains(r'''"sb-${Uri.parse(url).host.split(".").first}-auth-token"'''),
        reason: 'supabase_flutter changed the name: an update from 0.7.0 would log everybody out');
  });

  test('the app never asks to look through photos, films or music', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final p in ['READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE', 'READ_MEDIA_IMAGES', 'READ_MEDIA_VIDEO', 'READ_MEDIA_AUDIO']) {
      expect(manifest, contains('<uses-permission android:name="android.permission.$p" tools:node="remove" />'));
    }
  });

  test('Android makes no backup of the app', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final line in ['android:allowBackup="false"', 'android:fullBackupContent="false"', 'android:dataExtractionRules="@xml/data_extraction_rules"']) {
      expect(manifest, contains(line));
    }
    final rules = File('android/app/src/main/res/xml/data_extraction_rules.xml').readAsStringSync();
    expect(rules, isNot(contains('<include')));
    for (final part in ['cloud-backup', 'device-transfer']) {
      final block = RegExp('<$part>(.*?)</$part>', dotAll: true).firstMatch(rules)![1]!;
      for (final d in ['root', 'file', 'database', 'sharedpref', 'external', 'device_root', 'device_file', 'device_database', 'device_sharedpref']) {
        expect(block, contains('<exclude domain="$d" path="." />'));
      }
    }
  });
}

String _packagePath(String name) {
  final config = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map<String, dynamic>;
  final p = (config['packages'] as List).cast<Map<String, dynamic>>().firstWhere((x) => x['name'] == name);
  return Uri.parse('${p['rootUri']}/lib/src/supabase.dart').toFilePath();
}

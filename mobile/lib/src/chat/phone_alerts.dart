import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';

/// "New message" on a phone whose app is closed. Google's Firebase brings it and the phone shows it by itself: no code of this app runs
/// then, and the chats stay closed. This one does nothing: for an app that was built without the club's Firebase file.
class PhoneAlerts {
  const PhoneAlerts();

  /// Whether this app can have alerts at all.
  Future<bool> get possible async => false;

  /// Whether the phone lets the app show them.
  Future<bool> get allowed async => false;

  /// Asks the member. The phone asks only once or twice in its life, so this is called only after a tap on "Turn on".
  Future<bool> ask() async => false;

  /// This app's number at Google, or null when it can't be had now.
  Future<String?> address() async => null;

  /// Google gave the app another number.
  Stream<String> get newAddress => const Stream.empty();

  /// Google forgets the number.
  Future<void> forget() async {}

  /// The group whose alert opened the app, once.
  Future<String?> get openedWith async => null;

  /// The groups whose alerts were tapped while the app was in the back.
  Stream<String> get taps => const Stream.empty();

  /// Takes the alerts away that still show: the member is here now.
  Future<void> clear() async {}
}

class FirebaseAlerts extends PhoneAlerts {
  FirebaseAlerts();

  static const _phone = MethodChannel('anchorclub/alerts'); // MainActivity.kt, AppDelegate.swift
  FirebaseMessaging get _google => FirebaseMessaging.instance;
  String? _group(RemoteMessage? m) => m?.data['chat'] as String?;

  // Without the club's file (android/app/google-services.json, on iPhones GoogleService-Info.plist) the app goes on without alerts. Android's
  // Firebase says so itself. On an iPhone the app looks first, because Firebase may stop the whole app without its file.
  @override
  late final Future<bool> possible = () async {
    try {
      if (Platform.isIOS ? await _phone.invokeMethod<bool>('ready') != true : !Platform.isAndroid) return false;
      await Firebase.initializeApp();
      return true;
    } catch (_) {
      return false;
    }
  }();

  static bool _yes(NotificationSettings s) => s.authorizationStatus == AuthorizationStatus.authorized || s.authorizationStatus == AuthorizationStatus.provisional;

  @override
  Future<bool> get allowed async => _yes(await _google.getNotificationSettings());

  @override
  Future<bool> ask() async => _yes(await _google.requestPermission());

  @override
  Future<String?> address() async {
    try {
      final first = _google.onRegistered.first.timeout(const Duration(seconds: 20));
      unawaited(first.then((_) {}, onError: (_) {})); // register() may fail before anybody waits for it
      await _google.register();
      return await first;
    } catch (_) {
      return null; // no connection, or a phone without Google's services
    }
  }

  @override
  Stream<String> get newAddress => _google.onRegistered;

  @override
  Future<void> forget() async {
    try {
      await _google.unregister();
    } catch (_) {
      // Without a connection. The server doesn't tell a phone that is logged out.
    }
  }

  @override
  Future<String?> get openedWith async => _group(await _google.getInitialMessage());

  @override
  Stream<String> get taps => FirebaseMessaging.onMessageOpenedApp.map(_group).where((g) => g != null).cast<String>();

  @override
  Future<void> clear() async {
    try {
      await _phone.invokeMethod<void>('clear');
    } catch (_) {}
  }
}

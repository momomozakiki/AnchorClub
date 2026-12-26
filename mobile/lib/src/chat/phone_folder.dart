import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _files = MethodChannel('anchorclub/files'); // AppDelegate.swift

/// iPhone: leaves the chat folder out of iCloud and computer backups, and lets it be written while the phone is locked again after its first
/// unlock (docs/iphone.md). Android does the same for the whole app in AndroidManifest.xml. It is asked for at each start, because the
/// mark belongs to the folder and a new folder has none.
Future<void> keepOutOfBackups(String folder) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return;
  try {
    await _files.invokeMethod<void>('private', folder);
  } catch (e, s) {
    // Chat goes on: a copy in a backup can't be opened, because its key never leaves this phone.
    FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s, library: 'chat'));
  }
}

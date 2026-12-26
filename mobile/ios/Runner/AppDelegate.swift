import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    // lib/src/chat/phone_folder.dart
    FlutterMethodChannel(name: "anchorclub/files", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "private", let path = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        var folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try FileManager.default.setAttributes(
          [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: path)
        result(nil)
      } catch {
        result(FlutterError(code: "files", message: error.localizedDescription, details: nil))
      }
    }

    // lib/src/chat/phone_alerts.dart
    FlutterMethodChannel(name: "anchorclub/alerts", binaryMessenger: messenger).setMethodCallHandler { call, result in
      switch call.method {
      case "clear":
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        result(nil)
      case "ready":
        // The club's Firebase file. Without it the app has no alerts, and Firebase must not be started.
        result(Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

package club.anchorclub.anchorclub_mobile

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// The "fragment" kind: the phone's own fingerprint and PIN window (chat's lock) needs it.
class MainActivity : FlutterFragmentActivity() {
    private val notifications get() = getSystemService(NotificationManager::class.java)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Chat alerts: the name the member sees in the phone's settings. "messages" is also in AndroidManifest.xml and in the function chat-alert.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(NotificationChannel("messages", "New messages", NotificationManager.IMPORTANCE_HIGH))
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The app is open: "New message" needn't show any more (lib/src/chat/phone_alerts.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "anchorclub/alerts").setMethodCallHandler { call, result ->
            if (call.method == "clear") {
                notifications.cancelAll()
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }
}

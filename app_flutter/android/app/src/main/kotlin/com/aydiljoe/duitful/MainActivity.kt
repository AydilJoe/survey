package com.aydiljoe.duitful

import android.content.Intent
import android.os.Bundle
import androidx.activity.enableEdgeToEdge
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import com.aydiljoe.duitful.plugins.NotificationListenerPlugin

class MainActivity : FlutterFragmentActivity() {
    private var legacy: LegacyMove? = null
    private var kit: DuitfulKit? = null
    private var capture: NotificationListenerPlugin? = null
    private var shared: SharedIn? = null
    private var live: DuitfulLive? = null
    private var video: DuitfulVideo? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Android 15+ draws apps edge to edge for SDK 35 targets. Turning it on
        // here too gives older Android the same layout (transparent status and
        // navigation bars, the Flutter UI padding itself), which is what Play
        // Console's "Edge-to-edge may not display for all users" asks for.
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Moving data over from the Capacitor app (LegacyMove.kt).
        legacy = LegacyMove(this, flutterEngine.dartExecutor.binaryMessenger)
        // Receipt scan: text reading and the document scanner (DuitfulKit.kt).
        kit = DuitfulKit(this, flutterEngine.dartExecutor.binaryMessenger)
        // Bank alerts and the quick-add notification (plugins/*.java, the
        // same classes as the Capacitor app so notification access carries over).
        capture = NotificationListenerPlugin(this, flutterEngine.dartExecutor.binaryMessenger)
        // Share / Open with: statement PDFs and photos (SharedIn.kt).
        shared = SharedIn(this, flutterEngine.dartExecutor.binaryMessenger)
        // Talk with Kira's live voice: mic + speaker at once (DuitfulLive.kt).
        live = DuitfulLive(this, flutterEngine.dartExecutor.binaryMessenger)
        // Kira's story shared as a short video (DuitfulVideo.kt).
        video = DuitfulVideo(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        shared?.onNewIntent(intent)
    }

    @Deprecated("The document scanner answers through startIntentSenderForResult.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (kit?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (kit?.onPermissionResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        legacy?.dispose()
        legacy = null
        kit?.dispose()
        kit = null
        capture?.dispose()
        capture = null
        shared?.dispose()
        shared = null
        live?.dispose()
        live = null
        video?.dispose()
        video = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

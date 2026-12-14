package com.aydiljoe.duitful

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    private var legacy: LegacyMove? = null
    private var kit: DuitfulKit? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Moving data over from the Capacitor app (LegacyMove.kt).
        legacy = LegacyMove(this, flutterEngine.dartExecutor.binaryMessenger)
        // Receipt scan: text reading and the document scanner (DuitfulKit.kt).
        kit = DuitfulKit(this, flutterEngine.dartExecutor.binaryMessenger)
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
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

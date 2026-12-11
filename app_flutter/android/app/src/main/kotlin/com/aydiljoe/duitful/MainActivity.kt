package com.aydiljoe.duitful

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    private var legacy: LegacyMove? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Moving data over from the Capacitor app (LegacyMove.kt).
        legacy = LegacyMove(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        legacy?.dispose()
        legacy = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

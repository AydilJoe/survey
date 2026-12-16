package com.aydiljoe.duitful

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.net.URI
import org.json.JSONObject

/**
 * Moving data over from the Capacitor app (lib/data/legacy.dart).
 *
 * The Capacitor app kept its data in its WebView, at https://localhost. A
 * WebView in this app at that same address sees the same localStorage and
 * IndexedDB (same app, same WebView data folder), so this opens one, hidden
 * and never on screen, on a blank page served from memory, runs the script
 * Dart sends (assets/legacy_move.js) and hands each message it posts back
 * over the `duitful/legacy` channel. Nothing goes to the network, and the
 * script only reads.
 *
 * Dart: `run` {session, origin, script} → true once started; `stop`
 * {session}. Back to Dart: `message` {session, body}, body being the
 * script's JSON text. A run that goes quiet for [IDLE_MS] gets a "failed".
 */
class LegacyMove(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private class Run(val web: WebView, val script: String) {
        var started = false
        var idle: Runnable? = null
    }

    private val channel = MethodChannel(messenger, "duitful/legacy")
    private val main = Handler(Looper.getMainLooper())
    private val runs = HashMap<Int, Run>()

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "run" -> {
                val session = call.argument<Int>("session")
                val origin = call.argument<String>("origin")
                val script = call.argument<String>("script")
                if (session == null || origin == null || script == null) {
                    result.success(false)
                } else {
                    result.success(start(session, origin, script))
                }
            }
            "stop" -> {
                call.argument<Int>("session")?.let { finish(it) }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Closes every run, when the activity goes. */
    fun dispose() {
        for (session in runs.keys.toList()) finish(session)
        channel.setMethodCallHandler(null)
    }

    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface", "AddJavascriptInterface")
    private fun start(session: Int, origin: String, script: String): Boolean {
        finish(session)
        // Only the old app's own addresses.
        val uri = try {
            URI(origin)
        } catch (e: Exception) {
            return false
        }
        if (uri.host != "localhost" || (uri.scheme != "https" && uri.scheme != "http")) {
            return false
        }
        val web = try {
            WebView(activity)
        } catch (e: Throwable) {
            // No WebView on this phone (switched off or updating).
            return false
        }
        val run = Run(web, script)
        runs[session] = run
        web.settings.javaScriptEnabled = true
        web.settings.domStorageEnabled = true
        web.settings.allowFileAccess = false
        web.settings.allowContentAccess = false
        web.addJavascriptInterface(Bridge(session), BRIDGE)
        web.webViewClient = object : WebViewClient() {
            // Anything the page asks for gets an empty answer from memory.
            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?,
            ): WebResourceResponse =
                WebResourceResponse("text/html", "utf-8", ByteArrayInputStream(ByteArray(0)))

            override fun onPageFinished(view: WebView?, url: String?) {
                val r = runs[session] ?: return
                if (r.web !== view || r.started) return
                r.started = true
                watch(session, r)
                r.web.evaluateJavascript(r.script, null)
            }
        }
        watch(session, run)
        try {
            // The page is ours; the base address makes it the old app's
            // origin, so its storage is the old app's.
            web.loadDataWithBaseURL(
                "$origin/",
                "<!doctype html><html><head><meta charset=\"utf-8\"></head><body></body></html>",
                "text/html",
                "utf-8",
                null,
            )
        } catch (e: Throwable) {
            finish(session)
            return false
        }
        return true
    }

    private inner class Bridge(private val session: Int) {
        // Called on the WebView's own thread.
        @JavascriptInterface
        fun post(body: String?) {
            if (body == null) return
            main.post { deliver(session, body) }
        }
    }

    private fun deliver(session: Int, body: String) {
        val r = runs[session] ?: return
        watch(session, r)
        channel.invokeMethod("message", mapOf("session" to session, "body" to body))
        // "done" and "failed" are short; a photo never needs parsing here.
        if (body.length < 200) {
            val kind = try {
                JSONObject(body).optString("kind")
            } catch (e: Exception) {
                ""
            }
            if (kind == "done" || kind == "failed") finish(session)
        }
    }

    private fun watch(session: Int, r: Run) {
        r.idle?.let { main.removeCallbacks(it) }
        val idle = Runnable {
            if (runs[session] === r) {
                channel.invokeMethod(
                    "message",
                    mapOf("session" to session, "body" to "{\"kind\":\"failed\"}"),
                )
                finish(session)
            }
        }
        r.idle = idle
        main.postDelayed(idle, IDLE_MS)
    }

    private fun finish(session: Int) {
        val r = runs.remove(session) ?: return
        r.idle?.let { main.removeCallbacks(it) }
        try {
            r.web.stopLoading()
            r.web.removeJavascriptInterface(BRIDGE)
            r.web.destroy()
        } catch (e: Throwable) {
        }
    }

    private companion object {
        const val BRIDGE = "DuitfulMove"
        const val IDLE_MS = 15_000L
    }
}

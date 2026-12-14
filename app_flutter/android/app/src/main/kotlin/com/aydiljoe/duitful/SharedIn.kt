package com.aydiljoe.duitful

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Share / Open with Duitful (the Capacitor app's keepShared / takeSharedFiles
 * in DuitfulKitPlugin.java): a statement PDF or photos from a bank app, Mail
 * or Files. The intent only carries content:// pointers; they are kept here
 * until the app is unlocked and asks. Channel `duitful/share`:
 *
 *  - `take` → `[{path, mime, name}]`: each file copied once into the cache
 *    (`cache/shared/`, emptied first), then forgotten. PDFs and images only,
 *    at most [MAX_FILES], each at most [MAX_BYTES].
 *  - `shared` (to Dart): something new arrived while the app was open.
 */
class SharedIn(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "duitful/share")
    private val io = Executors.newSingleThreadExecutor()
    private val kept = mutableListOf<Uri>()

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> take(result)
                else -> result.notImplemented()
            }
        }
        // Launched by Share / Open with.
        keep(activity.intent)
    }

    /** A new intent while the app is open: keep it, then tell Dart. */
    fun onNewIntent(intent: Intent) {
        if (keep(intent)) channel.invokeMethod("shared", null)
    }

    @Suppress("DEPRECATION")
    private fun keep(intent: Intent?): Boolean {
        if (intent == null) return false
        val action = intent.action ?: return false
        val found = mutableListOf<Uri>()
        try {
            when (action) {
                Intent.ACTION_SEND ->
                    (intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let { found.add(it) }
                Intent.ACTION_SEND_MULTIPLE ->
                    intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                        ?.filterNotNull()?.let { found.addAll(it) }
                Intent.ACTION_VIEW -> {
                    val d = intent.data
                    if (d != null && d.scheme == "content") found.add(d)
                }
            }
        } catch (e: Exception) {
            return false
        }
        if (found.isEmpty()) return false
        synchronized(kept) {
            kept.clear()
            kept.addAll(found.take(MAX_FILES))
        }
        // Handled once: a relaunch from Recents mustn't bring them back.
        intent.action = Intent.ACTION_MAIN
        return true
    }

    private fun take(result: MethodChannel.Result) {
        val list = synchronized(kept) { kept.toList().also { kept.clear() } }
        io.execute {
            val out = mutableListOf<Map<String, String>>()
            val dir = File(activity.cacheDir, "shared")
            dir.deleteRecursively()
            dir.mkdirs()
            list.forEachIndexed { i, u ->
                try {
                    val cr = activity.contentResolver
                    val mime = cr.getType(u) ?: return@forEachIndexed
                    if (mime != "application/pdf" && !mime.startsWith("image/")) return@forEachIndexed
                    var name = "shared"
                    cr.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                        if (c.moveToFirst() && !c.isNull(0)) name = c.getString(0)
                    }
                    val ext = if (mime == "application/pdf") "pdf" else (mime.substringAfter('/').ifEmpty { "jpg" })
                    val file = File(dir, "in-$i.$ext")
                    var size = 0L
                    var tooBig = false
                    cr.openInputStream(u)?.use { input ->
                        file.outputStream().use { o ->
                            val buf = ByteArray(65536)
                            while (true) {
                                val n = input.read(buf)
                                if (n <= 0) break
                                size += n
                                if (size > MAX_BYTES) { tooBig = true; break }
                                o.write(buf, 0, n)
                            }
                        }
                    } ?: return@forEachIndexed
                    if (tooBig || size == 0L) {
                        file.delete()
                        return@forEachIndexed
                    }
                    out.add(mapOf("path" to file.path, "mime" to mime, "name" to name))
                } catch (e: Exception) {
                    Log.w("DuitfulShare", "shared file unreadable", e)
                }
            }
            activity.runOnUiThread { result.success(out) }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        io.shutdown()
    }

    companion object {
        const val MAX_FILES = 12
        const val MAX_BYTES = 25L * 1024 * 1024
    }
}

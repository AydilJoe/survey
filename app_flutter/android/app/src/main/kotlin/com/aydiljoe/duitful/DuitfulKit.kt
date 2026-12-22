package com.aydiljoe.duitful

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import android.os.Build
import com.aydiljoe.duitful.plugins.DuitfulAi
import com.aydiljoe.duitful.plugins.DuitfulEntities
import com.aydiljoe.duitful.plugins.DuitfulRelayWatch
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

/**
 * The phone's own kits for the receipt scan (DuitfulKitPlugin.java and
 * DuitfulKitTextReader.java in the Capacitor app). Channel `duitful/kit`:
 *
 *  - `recognizeText {path}` → `{text, words: [{text, x0, y0, x1, y1}]}`, image
 *    pixels, top-left origin. ML Kit v2 from Play services (Chinese + Latin,
 *    Latin alone when the Chinese model isn't there). On the phone only.
 *  - `scanDocument {pages}` → `{paths}` (JPEG files in the cache), `{cancelled}`
 *    or an error, from ML Kit's document scanner.
 *  - `speechAvailable {lang}` → `{available, onDevice}`; `speechStart {lang,
 *    hints}` → `{text}` once the listen ends (DuitfulSpeech.kt), with
 *    `speechPartial {text}` and `speechLevel {level}` sent back while it
 *    listens; `speechStop` ends it. RECORD_AUDIO is asked at the first
 *    listen; refused → error DENIED.
 *  - `playSound {wav}`: one short bubble / save tone (DuitfulSound.kt).
 *  - `playTune {mp3, volume, slot}`: Kira's sound, or in slot "scene" the
 *    story scene's (a WAV), over any music, quiet when the
 *    ringer is on silent or vibrate; `stopTune` ends it.
 *  - `aiStatus` → `{available, reason}`; `aiReadReceipt {text}`,
 *    `aiReadAlert {text, categories}`, `aiReadVoice {text, categories}`,
 *    `aiWriteRecap {facts}` → `{json}`: Gemini Nano through ML Kit's Prompt
 *    API (DuitfulAi.java), on the phone, Android 8+. The app checks every
 *    answer against its own text; the model never sets an amount.
 *  - `extractEntities {text}` → `{money, dates}`: ML Kit Entity Extraction
 *    (DuitfulEntities.java), its English model downloaded once.
 *  - `relayWatch {boxes, seen, on, strings}`: the background "I've paid"
 *    check (DuitfulRelayWatch.java, WorkManager every ~15 minutes).
 */
private const val MIC_REQUEST = 7401

class DuitfulKit(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "duitful/kit")
    private var scanResult: MethodChannel.Result? = null

    /**
     * The scanner answers through the Activity Result API, as the Capacitor
     * kit did (its proven path); the old startIntentSenderForResult route is
     * kept only for an activity without a registry.
     */
    private val scanLauncher: ActivityResultLauncher<IntentSenderRequest>? =
        (activity as? ComponentActivity)?.let { a ->
            try {
                a.activityResultRegistry.register(
                    "duitful-scan",
                    ActivityResultContracts.StartIntentSenderForResult(),
                ) { res -> scanAnswered(res.resultCode, res.data) }
            } catch (t: Throwable) {
                Log.w("Duitful", "scan: no result registry", t)
                null
            }
        }
    private val main = Handler(Looper.getMainLooper())
    private val speech = DuitfulSpeech(activity)
    private var micWaiting: (() -> Unit)? = null
    private var micRefused: (() -> Unit)? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "recognizeText" -> recognize(call.argument<String>("path") ?: "", result)
                "scanDocument" -> scan(call.argument<Int>("pages") ?: 5, result)
                "speechAvailable" -> result.success(
                    mapOf(
                        "available" to DuitfulSpeech.available(activity),
                        "onDevice" to DuitfulSpeech.onDeviceAvailable(activity),
                    ),
                )
                "speechStart" -> speechStart(
                    call.argument<String>("lang") ?: "en-MY",
                    DuitfulSpeech.cleanHints(call.argument<List<*>>("hints")),
                    call.argument<Boolean>("continuous") == true,
                    result,
                )
                "micPermission" -> withMic(
                    { result.success(true) },
                    { result.success(false) },
                    { result.error("BUSY", "Already asking for the microphone", null) },
                )
                "speechStop" -> {
                    speech.stop()
                    result.success(null)
                }
                "relayWatch" -> relayWatch(
                    call.argument<List<*>>("boxes"),
                    call.argument<List<*>>("seen"),
                    call.argument<Boolean>("on") ?: false,
                    call.argument<Map<*, *>>("strings"),
                    result,
                )
                "playSound" -> {
                    DuitfulSound.play(call.argument<ByteArray>("wav"))
                    result.success(null)
                }
                "playTune" -> {
                    DuitfulSound.playTune(
                        activity.applicationContext,
                        call.argument<ByteArray>("mp3"),
                        (call.argument<Double>("volume") ?: 1.0).toFloat(),
                        call.argument<String>("slot") ?: "kira",
                    )
                    result.success(null)
                }
                "stopTune" -> {
                    DuitfulSound.stopTune(call.argument<String>("slot") ?: "kira")
                    result.success(null)
                }
                "aiStatus" -> if (Build.VERSION.SDK_INT < 26) {
                    result.success(mapOf("available" to false, "reason" to "unsupported"))
                } else {
                    guard(result) { DuitfulAi.status(activity, result) }
                }
                "aiReadReceipt", "aiReadAlert", "aiReadVoice", "aiWriteRecap" -> aiRead(
                    call.method,
                    call.argument<String>(if (call.method == "aiWriteRecap") "facts" else "text") ?: "",
                    call.argument<List<*>>("categories"),
                    result,
                )
                "extractEntities" -> {
                    val text = call.argument<String>("text") ?: ""
                    if (Build.VERSION.SDK_INT < 26) {
                        result.error("UNSUPPORTED", "Needs Android 8 or newer", null)
                    } else if (text.isBlank()) {
                        result.success(mapOf("money" to emptyList<Any>(), "dates" to emptyList<Any>()))
                    } else {
                        guard(result) { DuitfulEntities.extract(text, result) }
                    }
                }
                "syncWidget" -> {
                    syncWidget(call.arguments as? Map<*, *>)
                    result.success(true)
                }
                // Kira's boat, the other widget (KiraBoatWidget.kt).
                "boatHome" -> result.success(KiraBoat.home(activity))
                "boatShow" -> {
                    KiraBoat.show(
                        activity,
                        call.argument<Map<*, *>>("picture") ?: emptyMap<Any, Any>(),
                        call.argument<Map<*, *>>("layers") ?: emptyMap<Any, Any>())
                    result.success(true)
                }
                "boatClear" -> {
                    KiraBoat.clear(activity)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A throw from ML Kit (a phone without it) is an error, never a crash. */
    private fun guard(result: MethodChannel.Result, run: () -> Unit) {
        try {
            run()
        } catch (t: Throwable) {
            result.error("UNAVAILABLE", "Unavailable", null)
        }
    }

    /** One Gemini Nano call (DuitfulKitPlugin.java's aiRead* methods). */
    private fun aiRead(method: String, text: String, cats: List<*>?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 26) {
            result.error("UNSUPPORTED", "Needs Android 8 or newer", null)
            return
        }
        if (text.isBlank()) {
            result.error("EMPTY", "No text", null)
            return
        }
        val max = if (method == "aiReadVoice") 40 else 20
        val categories = (cats ?: emptyList<Any>())
            .mapNotNull { (it as? String)?.takeIf { c -> c.isNotEmpty() } }
            .take(max)
            .joinToString(", ")
        guard(result) {
            when (method) {
                "aiReadReceipt" -> DuitfulAi.readReceipt(activity, text, result)
                "aiReadAlert" -> DuitfulAi.readAlert(activity, text, categories, result)
                "aiReadVoice" -> DuitfulAi.readVoice(activity, text, categories, result)
                else -> DuitfulAi.writeRecap(activity, text, result)
            }
        }
    }

    /**
     * The split bills to watch while Duitful is closed (DuitfulRelayWatch.java):
     * `{boxes: [{id, key, ti, p: {personId: name}}], seen, on, strings}`.
     * Off or empty cancels the check and deletes the list.
     */
    private fun relayWatch(
        boxes: List<*>?,
        seen: List<*>?,
        on: Boolean,
        strings: Map<*, *>?,
        result: MethodChannel.Result,
    ) {
        Thread {
            try {
                DuitfulRelayWatch.update(
                    activity.applicationContext,
                    JSONArray(boxes ?: emptyList<Any>()),
                    JSONArray(seen ?: emptyList<Any>()),
                    on,
                    if (strings == null) null else JSONObject(strings),
                )
                activity.runOnUiThread { result.success(true) }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("FAILED", e.message, null) }
            }
        }.start()
    }

    /**
     * The home-screen widget's summary (syncWidget in DuitfulKitPlugin.java):
     * words, the month ring, counts and bill names, never an amount. Sent to
     * DuitfulWidgetProvider as an explicit in-app broadcast it keeps in memory.
     */
    private fun syncWidget(summary: Map<*, *>?) {
        if (summary == null) return
        val pkg = activity.packageName
        val sync = Intent("$pkg.WIDGET_SYNC")
        sync.setClassName(pkg, "$pkg.DuitfulWidgetProvider")
        for ((k, v) in summary) {
            val key = k as? String ?: continue
            when (v) {
                is Boolean -> sync.putExtra(key, v)
                is Int -> sync.putExtra(key, v)
                is Long -> sync.putExtra(key, v.toInt())
                is String -> sync.putExtra(key, v)
            }
        }
        activity.sendBroadcast(sync)
    }

    fun dispose() {
        speech.stop()
        scanLauncher?.unregister()
        channel.setMethodCallHandler(null)
    }

    private fun speechStart(
        lang: String,
        hints: ArrayList<String>,
        continuous: Boolean,
        result: MethodChannel.Result,
    ) {
        val go = {
            speech.start(lang, hints, continuous, object : DuitfulSpeech.Callback {
                override fun partial(text: String) {
                    channel.invokeMethod("speechPartial", mapOf("text" to text))
                }
                override fun level(level: Float) {
                    channel.invokeMethod("speechLevel", mapOf("level" to level.toDouble()))
                }
                override fun done(text: String) = result.success(mapOf("text" to text))
                override fun error(code: String, message: String) = result.error(code, message, null)
            })
        }
        withMic(
            go,
            { result.error("DENIED", "Microphone permission denied", null) },
            { result.error("BUSY", "Already asking for the microphone", null) },
        )
    }

    /** Runs [go] once the microphone is allowed (asking the first time). */
    private fun withMic(go: () -> Unit, refused: () -> Unit, busy: () -> Unit) {
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            go()
            return
        }
        if (micWaiting != null) {
            busy()
            return
        }
        micWaiting = go
        micRefused = refused
        ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.RECORD_AUDIO), MIC_REQUEST)
    }

    /** MainActivity hands the microphone answer back here. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != MIC_REQUEST) return false
        val go = micWaiting
        val no = micRefused
        micWaiting = null
        micRefused = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) go?.invoke() else no?.invoke()
        return true
    }

    private fun recognize(path: String, result: MethodChannel.Result) {
        val file = File(path)
        if (path.isEmpty() || !file.exists()) {
            result.error("IMAGE", "Unable to read the image", null)
            return
        }
        val image = try {
            InputImage.fromFilePath(activity, Uri.fromFile(file))
        } catch (e: Exception) {
            result.error("IMAGE", e.message, null)
            return
        }
        val zh: TextRecognizer? = try {
            TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
        } catch (e: Throwable) {
            null
        }
        if (zh == null) {
            latin(image, result)
            return
        }
        zh.process(image)
            .addOnSuccessListener { t -> zh.close(); result.success(toMap(t)) }
            .addOnFailureListener { zh.close(); latin(image, result) }
    }

    private fun latin(image: InputImage, result: MethodChannel.Result) {
        val r = try {
            TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        } catch (e: Throwable) {
            result.error("OCR", e.message, null)
            return
        }
        r.process(image)
            .addOnSuccessListener { t -> r.close(); result.success(toMap(t)) }
            .addOnFailureListener { e -> r.close(); result.error("OCR", e.message, null) }
    }

    private fun toMap(t: Text): Map<String, Any> {
        val words = ArrayList<Map<String, Any>>()
        for (b in t.textBlocks) for (l in b.lines) for (el in l.elements) {
            val box = el.boundingBox ?: continue
            words.add(
                mapOf(
                    "text" to el.text,
                    "x0" to box.left.toDouble(), "y0" to box.top.toDouble(),
                    "x1" to box.right.toDouble(), "y1" to box.bottom.toDouble(),
                ),
            )
        }
        return mapOf("text" to t.text, "words" to words)
    }

    private fun scan(pages: Int, result: MethodChannel.Result) {
        if (scanResult != null) {
            result.error("BUSY", "A scan is already open", null)
            return
        }
        scanResult = result
        try {
            startScan(pages.coerceIn(1, 20), 0)
        } catch (t: Throwable) {
            // A scanner that can't start falls back, never closes the app.
            Log.e("Duitful", "scan: threw", t)
            finishScan { it.error("UNAVAILABLE", t.message, null) }
        }
    }

    /**
     * The first scan on a phone can fail while Google Play services fetches
     * the scanner module; try again a few times before falling back.
     */
    private fun startScan(pages: Int, attempt: Int) {
        val options = GmsDocumentScannerOptions.Builder()
            .setGalleryImportAllowed(true)
            .setPageLimit(pages)
            .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_JPEG)
            .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
            .build()
        val scanner = GmsDocumentScanning.getClient(options)
        scanner.getStartScanIntent(activity)
            .addOnSuccessListener { sender ->
                try {
                    val launcher = scanLauncher
                    if (launcher != null) {
                        launcher.launch(IntentSenderRequest.Builder(sender).build())
                    } else {
                        activity.startIntentSenderForResult(sender, REQUEST_SCAN, null, 0, 0, 0)
                    }
                } catch (e: Exception) {
                    Log.e("Duitful", "scan: launch failed", e)
                    finishScan { it.error("UNAVAILABLE", e.message, null) }
                }
            }
            .addOnFailureListener { e ->
                Log.w("Duitful", "scan: not ready (try ${attempt + 1})", e)
                if (attempt < 3 && scanResult != null) {
                    main.postDelayed({
                        if (scanResult != null) {
                            try {
                                startScan(pages, attempt + 1)
                            } catch (t: Throwable) {
                                finishScan { it.error("UNAVAILABLE", t.message, null) }
                            }
                        }
                    }, 1_500L)
                } else {
                    finishScan { it.error("UNAVAILABLE", e.message, null) }
                }
            }
    }

    private fun finishScan(f: (MethodChannel.Result) -> Unit) {
        val r = scanResult ?: return
        scanResult = null
        f(r)
    }

    /** From MainActivity.onActivityResult; true when it was the scanner's. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_SCAN) return false
        scanAnswered(resultCode, data)
        return true
    }

    private fun scanAnswered(resultCode: Int, data: Intent?) {
        if (resultCode != Activity.RESULT_OK || data == null) {
            finishScan { it.success(mapOf("cancelled" to true)) }
            return
        }
        val pages = GmsDocumentScanningResult.fromActivityResultIntent(data)?.pages.orEmpty()
        val dir = File(activity.cacheDir, "scan").apply { mkdirs() }
        val paths = ArrayList<String>()
        pages.forEachIndexed { i, p ->
            try {
                val out = File(dir, "page-${System.currentTimeMillis()}-$i.jpg")
                activity.contentResolver.openInputStream(p.imageUri)?.use { inp ->
                    out.outputStream().use { inp.copyTo(it) }
                }
                paths.add(out.absolutePath)
            } catch (_: Exception) {
            }
        }
        finishScan { it.success(mapOf("paths" to paths)) }
    }

    companion object {
        private const val REQUEST_SCAN = 4711
    }
}

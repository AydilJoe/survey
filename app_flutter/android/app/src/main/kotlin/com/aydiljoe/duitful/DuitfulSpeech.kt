package com.aydiljoe.duitful

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import androidx.annotation.RequiresApi

/**
 * "Talk to Kira": Android's own SpeechRecognizer turns a short spoken spend
 * into text (DuitfulKitSpeech.java in the Capacitor app, kept in step).
 *
 *  - On-device first: on Android 12+ with an on-device recogniser,
 *    createOnDeviceSpeechRecognizer keeps the audio on the phone; otherwise
 *    the phone's default service with EXTRA_PREFER_OFFLINE.
 *  - Nothing is recorded or kept: text goes back to Dart, never the audio.
 *  - At most MAX_MS (30 s) per listen; the recogniser ends on silence. Every
 *    SpeechRecognizer call runs on the main thread, as the API requires.
 *  - Hints (EXTRA_BIASING_STRINGS) go only to the on-device recogniser on
 *    Android 13+, so names never reach a service off the phone.
 *  - Better than the Capacitor kit on Android 13+: the on-device recogniser
 *    is asked which languages it has (checkRecognitionSupport). An installed
 *    one is used straight away (same language, another region if needed); a
 *    missing one is downloaded in the background (triggerModelDownload) and
 *    this listen uses the phone's service. Results come formatted
 *    (EXTRA_ENABLE_FORMATTING: "RM12.50", not "twelve fifty").
 *  - That answer is kept per language for the session, so the next listen
 *    starts at once instead of losing its first words to the check.
 *  - Hold to talk (`continuous`): Android ends a listen at the first pause;
 *    while the finger is down the recogniser is started again and the words
 *    so far are kept, so a pause never stops it. Only the release (stop) or
 *    MAX_MS ends it. A tap on the mic still ends on silence, a little later
 *    than Android's default.
 *
 * The caller checks RECORD_AUDIO first.
 */
class DuitfulSpeech(context: Context) {

    interface Callback {
        fun partial(text: String)
        fun level(level: Float)
        fun done(text: String)
        fun error(code: String, message: String)
    }

    companion object {
        const val MAX_MS = 30_000L

        /** Per language: use the on-device recogniser, and its tag. */
        private val decided = HashMap<String, Pair<Boolean, String>>()

        fun onDeviceAvailable(ctx: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
            return try {
                SpeechRecognizer.isOnDeviceRecognitionAvailable(ctx)
            } catch (t: Throwable) {
                false
            }
        }

        fun available(ctx: Context): Boolean = try {
            onDeviceAvailable(ctx) || SpeechRecognizer.isRecognitionAvailable(ctx)
        } catch (t: Throwable) {
            false
        }

        /** Strings only, trimmed, 1–40 characters, no repeats, at most 100. */
        fun cleanHints(raw: List<*>?): ArrayList<String> {
            val seen = HashSet<String>()
            val out = ArrayList<String>()
            for (x in raw ?: emptyList<Any>()) {
                val t = (x as? String)?.trim() ?: continue
                if (t.isEmpty() || t.length > 40) continue
                if (!seen.add(t.lowercase())) continue
                out.add(t)
                if (out.size >= 100) break
            }
            return out
        }
    }

    private val ctx = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private var rec: SpeechRecognizer? = null
    private var cb: Callback? = null
    private var lang = "en-MY"
    private var last = ""
    private var triedFallback = false
    private var hints: ArrayList<String>? = null

    /** Hold to talk: listen again after each pause until stop(). */
    private var continuous = false

    /** Words from the segments already finished in a continuous listen. */
    private var committed = ""
    private var stopping = false
    private var startedAt = 0L
    private var onDeviceNow = false
    private var retried = false

    /** The language the caller asked for (the cache's key). */
    private var asked = "en-MY"

    /** Bumped on every listen, so a late safety net never ends the next one. */
    private var gen = 0
    private val timeout = Runnable { stop() }

    fun start(
        language: String?,
        hintList: ArrayList<String>?,
        keepListening: Boolean,
        callback: Callback,
    ) {
        main.post {
            if (cb != null) {
                callback.error("BUSY", "Already listening")
                return@post
            }
            cb = callback
            gen++
            lang = if (language.isNullOrEmpty()) "en-MY" else language
            asked = lang
            hints = hintList
            last = ""
            committed = ""
            stopping = false
            retried = false
            continuous = keepListening
            startedAt = SystemClock.uptimeMillis()
            triedFallback = false
            main.postDelayed(timeout, MAX_MS)
            val known = decided[lang]
            if (known != null) {
                lang = known.second
                begin(known.first)
            } else {
                chooseThenBegin()
            }
        }
    }

    /** Android 13+: ask the on-device recogniser what it has first. */
    private fun chooseThenBegin() {
        val onDevice = onDeviceAvailable(ctx)
        if (onDevice && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val probe = try {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx)
            } catch (t: Throwable) {
                null
            }
            if (probe != null) {
                val mine = gen
                val want = lang
                var answered = false
                val decide = { useOnDevice: Boolean ->
                    if (!answered) {
                        answered = true
                        try { probe.destroy() } catch (_: Throwable) {}
                        if (cb != null && gen == mine) {
                            decided[want] = Pair(useOnDevice, lang)
                            // The probe just let go: give the service a beat.
                            main.postDelayed({
                                if (cb != null && gen == mine) begin(useOnDevice)
                            }, 120L)
                        }
                    }
                }
                try {
                    probe.checkRecognitionSupport(
                        intentFor(lang, true),
                        ctx.mainExecutor,
                        object : RecognitionSupportCallback {
                            override fun onSupportResult(support: RecognitionSupport) {
                                if (!answered) decide(pickOnDevice(support, probe))
                            }

                            override fun onError(error: Int) = decide(true)
                        },
                    )
                    // A recogniser that never answers: carry on as before.
                    main.postDelayed({ decide(true) }, 800L)
                    return
                } catch (t: Throwable) {
                    Log.w("Duitful", "speech: checkRecognitionSupport threw", t)
                    try { probe.destroy() } catch (_: Throwable) {}
                }
            }
        }
        begin(onDevice)
    }

    /** True when this language (or another region of it) is on the phone. */
    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun pickOnDevice(s: RecognitionSupport, probe: SpeechRecognizer): Boolean {
        val want = lang.lowercase()
        val base = want.substringBefore('-')
        fun match(list: List<String>): String? =
            list.firstOrNull { it.lowercase() == want }
                ?: list.firstOrNull { it.lowercase().substringBefore('-') == base }
        match(s.installedOnDeviceLanguages)?.let {
            lang = it
            return true
        }
        if (match(s.pendingOnDeviceLanguages) == null) {
            match(s.supportedOnDeviceLanguages)?.let { tag ->
                try {
                    probe.triggerModelDownload(intentFor(tag, true))
                } catch (t: Throwable) {
                    Log.w("Duitful", "speech: model download refused", t)
                }
            }
        }
        return false
    }

    /** Released, timed out or cancelled: finish with what was heard. */
    fun stop() {
        main.post {
            if (cb == null) return@post
            stopping = true
            // Between two segments of a continuous listen: done already.
            val r = rec ?: run {
                finish(heard(last))
                return@post
            }
            val mine = gen
            try {
                r.stopListening()
            } catch (t: Throwable) {
                finish(heard(last))
                return@post
            }
            // A safety net in case the service never answers after stopping.
            main.postDelayed({ if (cb != null && gen == mine) finish(heard(last)) }, 1_500L)
        }
    }

    /** The words so far: the finished segments, then [tail]. */
    private fun heard(tail: String): String =
        listOf(committed, tail.trim()).filter { it.isNotEmpty() }.joinToString(" ")

    /** Hold to talk: a segment ended on a pause; listen again. */
    private fun again(segment: String): Boolean {
        if (!continuous || stopping || cb == null) return false
        if (SystemClock.uptimeMillis() - startedAt > MAX_MS - 1_000L) return false
        committed = heard(segment)
        last = ""
        val mine = gen
        destroyRecognizer()
        main.postDelayed({ if (cb != null && gen == mine && !stopping) begin(onDeviceNow) }, 60L)
        return true
    }

    private fun begin(onDevice: Boolean): Boolean {
        onDeviceNow = onDevice
        destroyRecognizer()
        val r = try {
            if (onDevice && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx)
            } else {
                SpeechRecognizer.createSpeechRecognizer(ctx)
            }
        } catch (t: Throwable) {
            Log.w("Duitful", "speech: could not create a recogniser", t)
            null
        }
        if (r == null) {
            fail("UNAVAILABLE", "No speech recogniser")
            return false
        }
        rec = r
        r.setRecognitionListener(Listener(onDevice))
        val intent = intentFor(lang, onDevice)
        return try {
            r.startListening(intent)
            true
        } catch (t: Throwable) {
            Log.w("Duitful", "speech: startListening threw", t)
            fail("SPEECH", "Could not start listening")
            false
        }
    }

    private fun intentFor(tag: String, onDevice: Boolean): Intent =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, tag)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, tag)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, ctx.packageName)
            // Hold on through a short pause (services that honour it).
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2_500L)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 2_000L)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS, 1_500L)
            if (onDevice && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val h = hints
                if (!h.isNullOrEmpty()) putStringArrayListExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, h)
                putExtra(RecognizerIntent.EXTRA_ENABLE_FORMATTING, RecognizerIntent.FORMATTING_OPTIMIZE_QUALITY)
                putExtra(RecognizerIntent.EXTRA_HIDE_PARTIAL_TRAILING_PUNCTUATION, true)
            }
        }

    private inner class Listener(private val onDevice: Boolean) : RecognitionListener {
        private var lastLevelMs = 0L

        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {
            val c = cb ?: return
            val now = SystemClock.uptimeMillis()
            if (now - lastLevelMs < 48L) return
            lastLevelMs = now
            // Roughly -2..10 dB to 0..1; only the float goes to Dart.
            c.level(((rmsdB + 2f) / 12f).coerceIn(0f, 1f))
        }
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(eventType: Int, params: Bundle?) {}

        override fun onPartialResults(partialResults: Bundle?) {
            val text = first(partialResults)
            if (text.isEmpty() || text == last) return
            val c = cb ?: return
            last = text
            c.partial(heard(text))
        }

        override fun onResults(results: Bundle?) {
            if (cb == null) return
            val text = first(results).ifEmpty { last }
            if (again(text)) {
                cb?.partial(committed)
                return
            }
            finish(heard(text))
        }

        override fun onError(error: Int) {
            if (cb == null) return
            // The on-device recogniser doesn't know this language: once, try
            // the phone's own service, still preferring offline.
            if (onDevice && !triedFallback && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                (error == SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED ||
                    error == SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE)
            ) {
                triedFallback = true
                decided[asked] = Pair(false, asked)
                lang = asked
                if (SpeechRecognizer.isRecognitionAvailable(ctx)) {
                    begin(false)
                    return
                }
            }
            // A recogniser that was still letting go (busy / client): once,
            // start again a moment later instead of giving up.
            if (!retried && !stopping &&
                (error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY || error == SpeechRecognizer.ERROR_CLIENT)
            ) {
                retried = true
                val mine = gen
                destroyRecognizer()
                main.postDelayed({ if (cb != null && gen == mine) begin(onDevice) }, 300L)
                return
            }
            when (error) {
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT ->
                    if (!again(last)) finish(heard(last))
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> fail("DENIED", "Microphone permission denied")
                SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> fail("BUSY", "The recogniser is busy")
                else -> {
                    val all = heard(last)
                    if (all.isNotEmpty()) finish(all) else fail("SPEECH", "Speech error $error")
                }
            }
        }
    }

    private fun first(b: Bundle?): String {
        val list = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        return list?.firstOrNull()?.trim() ?: ""
    }

    private fun finish(text: String) {
        val c = cb
        cleanup()
        c?.done(text)
    }

    private fun fail(code: String, message: String) {
        val c = cb
        cleanup()
        c?.error(code, message)
    }

    private fun cleanup() {
        cb = null
        main.removeCallbacks(timeout)
        destroyRecognizer()
    }

    private fun destroyRecognizer() {
        val r = rec ?: return
        try { r.cancel() } catch (_: Throwable) {}
        try { r.destroy() } catch (_: Throwable) {}
        rec = null
    }
}

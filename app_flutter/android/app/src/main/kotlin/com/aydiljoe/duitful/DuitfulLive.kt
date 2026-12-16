package com.aydiljoe.duitful

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.LinkedBlockingQueue
import kotlin.math.sqrt

/**
 * Talk with Kira's live voice (1.132.0): the microphone and the speaker at
 * once, like a phone call. lib/voice/live_audio.dart drives it.
 *
 * Channel `duitful/live`: `start` (the mic must already be allowed: the kit's
 * `micPermission`), `play` {pcm: 24 kHz 16-bit mono}, `flush` (Kira was
 * interrupted: drop what hasn't been heard), `stop`.
 * Events `duitful/live/events`: {mic: 16 kHz 16-bit mono, ~100 ms, level 0..1},
 * {speaking: bool}, {out: level 0..1}.
 *
 * Voice-communication mode, so the phone's echo canceller keeps Kira's own
 * voice out of the mic and the person can talk over her; the speaker (or a
 * headset) instead of the earpiece. Audio is only passed through, never kept.
 */
class DuitfulLive(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "duitful/live")
    private val events = EventChannel(messenger, "duitful/live/events")
    private val main = Handler(Looper.getMainLooper())
    private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private var sink: EventChannel.EventSink? = null
    @Volatile private var running = false
    private var record: AudioRecord? = null
    private var track: AudioTrack? = null
    private var aec: AcousticEchoCanceler? = null
    private var ns: NoiseSuppressor? = null
    private var micThread: Thread? = null
    private var outThread: Thread? = null
    private val queue = LinkedBlockingQueue<ByteArray>()
    @Volatile private var framesWritten = 0L
    @Volatile private var generation = 0
    @Volatile private var speaking = false
    private var oldMode = AudioManager.MODE_NORMAL
    private var oldSpeaker = false

    init {
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
            }
            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> start(result)
                "play" -> {
                    call.argument<ByteArray>("pcm")?.let { if (running && it.isNotEmpty()) queue.offer(it) }
                    result.success(null)
                }
                "flush" -> {
                    flush()
                    result.success(null)
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun emit(map: Map<String, Any>) {
        main.post { sink?.success(map) }
    }

    private fun start(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            result.error("DENIED", "Microphone permission denied", null)
            return
        }
        stop()
        try {
            oldMode = audio.mode
            @Suppress("DEPRECATION")
            oldSpeaker = audio.isSpeakerphoneOn
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            route()

            val inRate = 16000
            val minIn = AudioRecord.getMinBufferSize(inRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            val rec = AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                inRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                maxOf(minIn, inRate / 5 * 2),
            )
            if (rec.state != AudioRecord.STATE_INITIALIZED) {
                rec.release()
                throw IllegalStateException("mic")
            }
            if (AcousticEchoCanceler.isAvailable()) {
                aec = AcousticEchoCanceler.create(rec.audioSessionId)?.also { it.enabled = true }
            }
            if (NoiseSuppressor.isAvailable()) {
                ns = NoiseSuppressor.create(rec.audioSessionId)?.also { it.enabled = true }
            }
            record = rec

            val outRate = 24000
            val minOut = AudioTrack.getMinBufferSize(outRate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
            val t = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(outRate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build(),
                )
                .setBufferSizeInBytes(maxOf(minOut * 2, outRate / 5 * 2))
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setSessionId(rec.audioSessionId)
                .build()
            track = t
            running = true
            framesWritten = 0
            queue.clear()
            rec.startRecording()
            t.play()
            micThread = Thread({ micLoop(rec) }, "duitful-live-mic").also { it.start() }
            outThread = Thread({ outLoop(t) }, "duitful-live-out").also { it.start() }
            result.success(mapOf("aec" to (aec != null)))
        } catch (t: Throwable) {
            Log.w("Duitful", "live: start failed", t)
            stop()
            result.error("FAILED", t.message ?: "start", null)
        }
    }

    /** A headset or Bluetooth if one is connected, else the loudspeaker. */
    private fun route() {
        if (Build.VERSION.SDK_INT >= 31) {
            val devices = audio.availableCommunicationDevices
            val pick = devices.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                    it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
            } ?: devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
            if (pick != null) audio.setCommunicationDevice(pick)
        } else {
            @Suppress("DEPRECATION")
            val headset = audio.isWiredHeadsetOn || audio.isBluetoothScoOn
            @Suppress("DEPRECATION")
            audio.isSpeakerphoneOn = !headset
        }
    }

    private fun micLoop(rec: AudioRecord) {
        val buf = ByteArray(3200) // 100 ms at 16 kHz, 16-bit mono
        while (running) {
            var got = 0
            while (got < buf.size && running) {
                val n = rec.read(buf, got, buf.size - got)
                if (n <= 0) break
                got += n
            }
            if (!running || got <= 0) {
                if (running) Thread.sleep(10)
                continue
            }
            val chunk = buf.copyOf(got)
            emit(mapOf("mic" to chunk, "level" to level(chunk)))
        }
    }

    private fun outLoop(t: AudioTrack) {
        var lastLevelAt = 0L
        while (running) {
            val pcm = try {
                queue.poll(80, java.util.concurrent.TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {
                null
            }
            if (pcm == null) {
                if (speaking && queue.isEmpty() && t.playbackHeadPosition.toLong() >= framesWritten) {
                    speaking = false
                    emit(mapOf("speaking" to false))
                }
                continue
            }
            val gen = generation
            if (!speaking) {
                speaking = true
                emit(mapOf("speaking" to true))
            }
            var off = 0
            while (off < pcm.size && running && gen == generation) {
                val n = t.write(pcm, off, pcm.size - off)
                if (n <= 0) break
                off += n
            }
            framesWritten += off / 2
            val now = System.currentTimeMillis()
            if (now - lastLevelAt > 50) {
                lastLevelAt = now
                emit(mapOf("out" to level(pcm)))
            }
        }
    }

    /** Interrupted: what Kira hasn't said yet goes. */
    private fun flush() {
        generation++
        queue.clear()
        val t = track ?: return
        try {
            t.pause()
            t.flush()
            t.play()
            framesWritten = t.playbackHeadPosition.toLong()
        } catch (_: Throwable) {
        }
        if (speaking) {
            speaking = false
            emit(mapOf("speaking" to false))
        }
    }

    fun stop() {
        running = false
        generation++
        queue.clear()
        micThread?.interrupt()
        outThread?.interrupt()
        micThread = null
        outThread = null
        try { record?.stop() } catch (_: Throwable) {}
        try { record?.release() } catch (_: Throwable) {}
        record = null
        try { track?.pause(); track?.flush(); track?.release() } catch (_: Throwable) {}
        track = null
        try { aec?.release() } catch (_: Throwable) {}
        try { ns?.release() } catch (_: Throwable) {}
        aec = null
        ns = null
        if (speaking) {
            speaking = false
            emit(mapOf("speaking" to false))
        }
        try {
            if (Build.VERSION.SDK_INT >= 31) audio.clearCommunicationDevice()
            @Suppress("DEPRECATION")
            audio.isSpeakerphoneOn = oldSpeaker
            if (audio.mode == AudioManager.MODE_IN_COMMUNICATION) audio.mode = oldMode
        } catch (_: Throwable) {
        }
    }

    fun dispose() {
        stop()
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }

    companion object {
        /** RMS of 16-bit PCM as 0..1 (speech sits around 0.05–0.3). */
        fun level(pcm: ByteArray): Double {
            val n = pcm.size / 2
            if (n == 0) return 0.0
            var sum = 0.0
            var i = 0
            while (i + 1 < pcm.size) {
                val s = ((pcm[i].toInt() and 0xff) or (pcm[i + 1].toInt() shl 8)).toShort().toDouble() / 32768.0
                sum += s * s
                i += 2
            }
            return minOf(1.0, sqrt(sum / n) * 4.0)
        }
    }
}

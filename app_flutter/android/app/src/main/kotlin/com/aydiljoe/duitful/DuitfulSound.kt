package com.aydiljoe.duitful

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors

/**
 * Plays one short 16-bit mono PCM WAV (the bubble's bloop, blips and pop,
 * made in Dart: lib/sound/tones.dart) from memory. Sonification usage, so
 * it follows the phone's system / notification volume and stays out of
 * the way of music. Any failure just stays quiet.
 */
object DuitfulSound {
    private val main = Handler(Looper.getMainLooper())

    /** Built and started off the main thread, which Flutter's UI shares. */
    private val worker = Executors.newSingleThreadExecutor()

    fun play(wav: ByteArray?) {
        if (wav == null || wav.size <= 44 || Build.VERSION.SDK_INT < 23) return
        worker.execute { playNow(wav) }
    }

    private fun playNow(wav: ByteArray) {
        try {
            val rate = (wav[24].toInt() and 0xff) or ((wav[25].toInt() and 0xff) shl 8) or
                ((wav[26].toInt() and 0xff) shl 16) or ((wav[27].toInt() and 0xff) shl 24)
            val pcm = wav.copyOfRange(44, wav.size)
            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(rate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build(),
                )
                .setBufferSizeInBytes(pcm.size)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            track.write(pcm, 0, pcm.size)
            track.play()
            val ms = pcm.size / 2 * 1000L / rate + 120
            main.postDelayed({ runCatching { track.release() } }, ms)
        } catch (_: Throwable) {
        }
    }
}

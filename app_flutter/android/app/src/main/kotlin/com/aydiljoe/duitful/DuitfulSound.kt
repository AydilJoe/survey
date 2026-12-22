package com.aydiljoe.duitful

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaDataSource
import android.media.MediaPlayer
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

    /** Kira's sound and the story scene's, one of each; [worker] only. */
    private val tunes = HashMap<String, MediaPlayer>()

    /**
     * Kira's sound (assets/sound) at media volume. It never asks for audio
     * focus, so music carries on under it, and it stays quiet when the
     * ringer is on silent or vibrate.
     */
    fun playTune(context: Context, mp3: ByteArray?, volume: Float, slot: String) {
        if (mp3 == null || mp3.isEmpty() || Build.VERSION.SDK_INT < 23) return
        worker.execute {
            endTune(slot)
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (audio != null && audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return@execute
            val player = MediaPlayer()
            tunes[slot] = player
            try {
                player.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                player.setDataSource(Bytes(mp3))
                player.setVolume(volume, volume)
                player.setOnCompletionListener { done -> worker.execute { if (tunes[slot] === done) endTune(slot) } }
                player.prepare()
                player.start()
            } catch (_: Throwable) {
                endTune(slot)
            }
        }
    }

    fun stopTune(slot: String) {
        worker.execute { endTune(slot) }
    }

    private fun endTune(slot: String) {
        val player = tunes.remove(slot) ?: return
        // Down to nothing first, so muting never clicks.
        runCatching {
            if (player.isPlaying) {
                player.setVolume(0f, 0f)
                Thread.sleep(40)
                player.stop()
            }
        }
        runCatching { player.release() }
    }

    /** A sound already in memory, for [MediaPlayer]. */
    private class Bytes(private val data: ByteArray) : MediaDataSource() {
        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
            if (position >= data.size) return -1
            val n = minOf(size, data.size - position.toInt())
            System.arraycopy(data, position.toInt(), buffer, offset, n)
            return n
        }

        override fun getSize(): Long = data.size.toLong()

        override fun close() {}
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

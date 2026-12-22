package com.aydiljoe.duitful

import android.app.Activity
import android.content.Intent
import android.media.AudioManager
import android.os.Bundle

class SoundStage : Activity() {
    override fun onCreate(b: Bundle?) { super.onCreate(b); act(intent) }
    override fun onNewIntent(i: Intent) { super.onNewIntent(i); act(i) }

    private fun act(i: Intent) {
        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
        when (i.getStringExtra("do")) {
            "stop" -> { DuitfulSound.stopTune("kira"); DuitfulSound.stopTune("scene") }
            "stopscene" -> DuitfulSound.stopTune("scene")
            "scene" -> DuitfulSound.playTune(applicationContext, wav(), 1f, "scene")
            "vibrate" -> audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE
            "ring" -> audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
            else -> DuitfulSound.playTune(applicationContext, assets.open("flutter_assets/assets/sound/kira_surface.mp3").readBytes(), 0.8f, "kira")
        }
    }

    /** 12 seconds of stereo, as the app writes a scene's track. */
    private fun wav(): ByteArray {
        val n = 44100 * 12
        val b = java.nio.ByteBuffer.allocate(44 + n * 4).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        b.put("RIFF".toByteArray()).putInt(36 + n * 4).put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(2)
            .putInt(44100).putInt(44100 * 4).putShort(4).putShort(16).put("data".toByteArray()).putInt(n * 4)
        for (k in 0 until n) { val v = (3000 * Math.sin(k * 0.06)).toInt().toShort(); b.putShort(v).putShort(v) }
        return b.array()
    }
}

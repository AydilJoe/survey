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
            "stop" -> DuitfulSound.stopTune()
            "vibrate" -> audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE
            "ring" -> audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
            else -> DuitfulSound.playTune(applicationContext, assets.open("flutter_assets/assets/sound/kira_surface.mp3").readBytes(), 0.8f)
        }
    }
}

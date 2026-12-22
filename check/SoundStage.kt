package com.aydiljoe.duitful

import android.app.Activity
import android.os.Bundle

class SoundStage : Activity() {
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        if (intent.getStringExtra("do") == "stop") DuitfulSound.stopTune()
        else DuitfulSound.playTune(applicationContext, assets.open("flutter_assets/assets/sound/kira_surface.mp3").readBytes(), 0.8f)
    }
}

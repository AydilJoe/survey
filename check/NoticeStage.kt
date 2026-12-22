package com.aydiljoe.duitful
import android.app.Activity
import android.os.Bundle
import com.aydiljoe.duitful.plugins.DuitfulQuickAddNotifier
class NoticeStage : Activity() {
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        val n = intent.getStringExtra("look")
        DuitfulQuickAddNotifier.enable(this)
        DuitfulQuickAddNotifier.setKira(this, n?.let { assets.open("stage/notice__$it.png").readBytes() })
        finish()
    }
}

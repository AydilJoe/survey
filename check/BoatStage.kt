package com.aydiljoe.duitful

import android.app.Activity
import android.appwidget.*
import android.content.ComponentName
import android.os.Bundle
import android.util.Log
import android.util.SizeF
import android.view.ViewGroup
import android.widget.*
import org.json.JSONObject

/** Test only: a pretend home screen holding real boat widgets. */
class BoatStage : Activity() {
    private lateinit var host: AppWidgetHost

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        host = AppWidgetHost(this, 77)
        host.deleteHost()
        val m = AppWidgetManager.getInstance(this)
        val px = resources.displayMetrics.density
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(0xFF35506B.toInt()); setPadding(20, 120, 20, 20) }
        val sizes = when (intent.getStringExtra("page")) {
            "2" -> listOf(340 to 340, 170 to 110, 340 to 110, 110 to 210)
            else -> listOf(160 to 185, 340 to 185, 270 to 200)
        }
        for ((w, h) in sizes) {
            val id = host.allocateAppWidgetId()
            val opts = Bundle().apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, w); putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, w)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, h); putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, h)
                putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, arrayListOf(SizeF(w.toFloat(), h.toFloat()), SizeF(w * 1.6f, h * 0.7f)))
            }
            val ok = m.bindAppWidgetIdIfAllowed(id, ComponentName(this, KiraBoatWidgetProvider::class.java), opts)
            Log.i("BoatStage", "bound $id $ok ${w}x$h")
            if (!ok) continue
            val v = host.createView(this, id, m.getAppWidgetInfo(id))
            v.setPadding(0, 0, 0, 0)
            col.addView(v, LinearLayout.LayoutParams((w * px).toInt(), (h * px).toInt()).apply { bottomMargin = 24 })
        }
        setContentView(col, ViewGroup.LayoutParams(-1, -1))
        val state = intent.getStringExtra("state") ?: "rest"
        Log.i("BoatStage", "home=${KiraBoat.home(this)}")
        if (state == "rest") KiraBoat.clear(this) else {
            val p = JSONObject(assets.open("stage/$state/picture.json").reader().readText())
            val words = p.keys().asSequence().associateWith { p.get(it) }.toMutableMap()
            intent.getStringExtra("restOn")?.let { words["restOn"] = it }
            val layers = assets.list("stage/$state")!!.filter { it.endsWith(".png") }
                .associate { it.removeSuffix(".png") to assets.open("stage/$state/$it").readBytes() }
            KiraBoat.show(this, words, layers)
        }
        Log.i("BoatStage", "home=${KiraBoat.home(this)}")
    }
    override fun onStart() { super.onStart(); host.startListening() }
    override fun onStop() { host.stopListening(); super.onStop() }
}

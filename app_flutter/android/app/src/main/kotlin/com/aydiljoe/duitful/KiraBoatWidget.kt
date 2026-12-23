package com.aydiljoe.duitful

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.sqrt

/**
 * "Kira's boat": the app's own drawing of Kira in the paper boat, bobbing on
 * the person's water (lib/widget/boat_widget.dart decides what may be shown
 * and draws the layers). A widget of its own; DuitfulWidgetProvider is not
 * touched by it.
 */
class KiraBoatWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        KiraBoat.draw(context, manager, ids)

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle,
    ) = KiraBoat.draw(context, manager, intArrayOf(id))

    /** The last one was taken off the home screen: keep nothing. */
    override fun onDisabled(context: Context) = KiraBoat.forget(context)
}

/** What the boat widgets show, and where it is kept. Main thread only. */
object KiraBoat {
    private const val LINK = "duitful://action/boat"
    private const val REQUEST = 20
    private const val MIST = "Can't see the water yet"

    /** Under this height the title would squeeze the picture. */
    private const val TITLE_FROM_DP = 128f
    private const val TITLE_DP = 28f

    /** Wider than this for its height: the next drawing (kBoatShapes). */
    private const val WIDE = 1.3f
    private const val WIDER = 2.3f

    private class Shown(
        val title: String, val night: Boolean = false, val file: (String) -> File?)

    private class Layers(val back: Bitmap, val boat: Bitmap, val water: Bitmap)

    private fun ids(context: Context): IntArray =
        AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, KiraBoatWidgetProvider::class.java))

    /** none on the home screen, one with nothing kept (empty), or shown. */
    fun home(context: Context) = when {
        ids(context).isEmpty() -> "none"
        File(dir(context), "words.json").exists() -> "shown"
        else -> "empty"
    }

    /* ---- Kept in the app's own storage, never in a backup ---- */

    private fun dir(context: Context) = File(context.noBackupFilesDir, "kira_boat")

    fun show(context: Context, picture: Map<*, *>, layers: Map<*, *>) {
        val next = File(context.noBackupFilesDir, "kira_boat_next")
        next.deleteRecursively()
        next.mkdirs()
        for ((name, png) in layers) {
            if (name is String && png is ByteArray && name.matches(Regex("[abc]_[a-z]+"))) {
                File(next, "$name.png").writeBytes(png)
            }
        }
        val words = JSONObject()
        for (key in listOf("title", "restOn", "restTitle", "night")) {
            words.put(key, picture[key] as? String ?: "")
        }
        File(next, "words.json").writeText(words.toString())
        forget(context)
        next.renameTo(dir(context))
        redraw(context)
    }

    fun clear(context: Context) {
        forget(context)
        redraw(context)
    }

    fun forget(context: Context) {
        dir(context).deleteRecursively()
    }

    private fun redraw(context: Context) =
        draw(context, AppWidgetManager.getInstance(context), ids(context))

    /** The kept picture, or the misty one: nothing kept, or too old. */
    private fun shown(context: Context): Shown {
        val kept = dir(context)
        val words = try {
            JSONObject(File(kept, "words.json").readText())
        } catch (_: Exception) {
            return Shown(context.getString(R.string.kira_boat_rest)) { null }
        }
        val restOn = words.optString("restOn")
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        if (restOn.isNotEmpty() && today >= restOn) {
            return Shown(words.optString("restTitle").ifEmpty { MIST }) { null }
        }
        return Shown(words.optString("title"), words.optString("night").isNotEmpty()) {
            File(kept, "$it.png")
        }
    }

    /* ---- Drawing ---- */

    fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        val shown = shown(context)
        val decoded = HashMap<String, Layers>()
        for (id in ids) {
            val sizes = sizes(manager.getAppWidgetOptions(id))
            val shapes = sizes.map { shape(it) }.distinct()
            val one: (SizeF) -> RemoteViews = { size ->
                val shape = shape(size)
                // Two shapes in one update share the room (see [fit]).
                val layers = decoded.getOrPut("$shape${shapes.size}") {
                    layers(context, shown, shape, shapes.size)
                }
                views(context, shown, layers, size)
            }
            val all = when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ->
                    RemoteViews(sizes.associateWith(one))
                sizes.size == 2 -> RemoteViews(one(sizes[1]), one(sizes[0]))
                else -> one(sizes[0])
            }
            // A picture over the launcher's size limit (a folding phone
            // opened after it started) must not take the app down with it:
            // the widget keeps what it shows until the next update.
            try {
                manager.updateAppWidget(id, all)
            } catch (_: RuntimeException) {
            }
        }
    }

    /** The sizes the home screen may give it: upright first, then sideways. */
    private fun sizes(options: Bundle?): List<SizeF> {
        if (options == null) return listOf(SizeF(320f, 180f))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            @Suppress("DEPRECATION")
            val given = options.getParcelableArrayList<SizeF>(
                AppWidgetManager.OPTION_APPWIDGET_SIZES)
            val real = given.orEmpty().filter { it.width > 0 && it.height > 0 }.distinct()
            if (real.isNotEmpty()) return real.take(8)
        }
        fun dp(key: String) = options.getInt(key, 0).toFloat()
        val upright = SizeF(
            dp(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH),
            dp(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT))
        val sideways = SizeF(
            dp(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH),
            dp(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT))
        return listOf(upright, sideways).filter { it.width > 0 && it.height > 0 }.distinct()
            .ifEmpty { listOf(SizeF(320f, 180f)) }
    }

    private fun titled(size: SizeF) = size.height >= TITLE_FROM_DP

    private fun shape(size: SizeF): String {
        val height = size.height - if (titled(size)) TITLE_DP else 0f
        val wide = size.width / height
        return if (wide > WIDER) "c" else if (wide > WIDE) "b" else "a"
    }

    private fun layers(context: Context, shown: Shown, shape: String, shapes: Int): Layers {
        val rest = when (shape) {
            "a" -> intArrayOf(
                R.drawable.kira_boat_rest_a_back,
                R.drawable.kira_boat_rest_a_boat,
                R.drawable.kira_boat_rest_a_water)
            "b" -> intArrayOf(
                R.drawable.kira_boat_rest_b_back,
                R.drawable.kira_boat_rest_b_boat,
                R.drawable.kira_boat_rest_b_water)
            else -> intArrayOf(
                R.drawable.kira_boat_rest_c_back,
                R.drawable.kira_boat_rest_c_boat,
                R.drawable.kira_boat_rest_c_water)
        }
        val names = listOf("back", "boat", "water")
        val kept = names.map { name ->
            shown.file("${shape}_$name")?.let { BitmapFactory.decodeFile(it.path) }
        }
        // All three or none: layers from two pictures would not fit together.
        val whole = kept.all { it != null }
        val options = BitmapFactory.Options().apply { inScaled = false }
        val bitmaps = names.indices.map { i ->
            fit(context, if (whole) kept[i]!! else
                BitmapFactory.decodeResource(context.resources, rest[i], options), shapes)
        }
        return Layers(bitmaps[0], bitmaps[1], bitmaps[2])
    }

    /**
     * Android refuses a widget whose pictures take more than one and a half
     * screens of memory; stay well under it on a small phone.
     */
    private fun fit(context: Context, bitmap: Bitmap, shapes: Int): Bitmap {
        val screen = context.resources.displayMetrics
        val room = screen.widthPixels.toLong() * screen.heightPixels * 4
        val each = room / (3 * shapes)
        val size = bitmap.width.toLong() * bitmap.height * 4
        if (size <= each) return bitmap
        val scale = sqrt(each.toDouble() / size)
        return Bitmap.createScaledBitmap(
            bitmap, (bitmap.width * scale).toInt(), (bitmap.height * scale).toInt(), true)
    }

    private fun views(context: Context, shown: Shown, layers: Layers, size: SizeF): RemoteViews {
        val moving = Settings.Global.getFloat(
            context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
        val views = RemoteViews(
            context.packageName,
            if (moving) R.layout.kira_boat_bobbing else R.layout.kira_boat_still)
        views.setImageViewBitmap(R.id.kira_boat_back, layers.back)
        views.setImageViewBitmap(R.id.kira_boat_boat, layers.boat)
        views.setImageViewBitmap(R.id.kira_boat_water, layers.water)
        views.setTextViewText(R.id.kira_boat_title, shown.title)
        // The sand under the words goes dark with a night sky above it.
        views.setInt(
            R.id.kira_boat_title, "setBackgroundColor",
            context.getColor(
                if (shown.night) R.color.kira_boat_sand_night else R.color.kira_boat_sand))
        views.setTextColor(
            R.id.kira_boat_title,
            context.getColor(
                if (shown.night) R.color.kira_boat_ink_night else R.color.kira_boat_ink))
        views.setViewVisibility(
            R.id.kira_boat_title, if (titled(size)) View.VISIBLE else View.GONE)
        views.setContentDescription(
            android.R.id.background,
            "${context.getString(R.string.kira_boat_label)}. ${shown.title}")
        val open = Intent(Intent.ACTION_VIEW, Uri.parse(LINK))
            .setClassName(context.packageName, "com.aydiljoe.duitful.MainActivity")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        views.setOnClickPendingIntent(
            android.R.id.background,
            PendingIntent.getActivity(
                context, REQUEST, open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        return views
    }
}

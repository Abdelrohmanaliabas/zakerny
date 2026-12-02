package com.zakerny.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.util.DisplayMetrics
import android.view.WindowManager
import io.flutter.FlutterInjector
import org.json.JSONArray
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

object LockScreenRenderer {
    const val CUSTOM_BG_FILENAME = "lock_screen_custom_bg.jpg"

    private const val KEY_BG_MODE = "lock_bg_mode"
    private const val KEY_PRESET_ASSET = "lock_preset_asset"
    private const val KEY_LAYOUT_STYLE = "lock_layout_style"
    private const val KEY_SHOW_PRAYERS = "lock_show_prayers"
    private const val KEY_OFFSET_RATIO = "lock_vertical_offset"
    private const val KEY_SCRIM_OPACITY = "lock_scrim_opacity"
    private const val KEY_FONT_SCALE = "lock_font_scale"
    private const val KEY_MANUAL_SEED = "lock_manual_seed"
    private const val KEY_ITEMS_JSON = "lock_screen_items_json"
    private const val KEY_PRAYER_SCHEDULE_JSON = "prayer_schedule_json"

    data class LockItem(
        val type: String,
        val header: String,
        val text: String,
    )

    data class PrayerEntry(
        val key: String,
        val name: String,
        val timeMillis: Long,
    )

    fun getScreenDimensions(context: Context): Pair<Int, Int> {
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = wm.currentWindowMetrics.bounds
            Pair(max(720, bounds.width()), max(1280, bounds.height()))
        } else {
            val dm = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(dm)
            Pair(max(720, dm.widthPixels), max(1280, dm.heightPixels))
        }
    }

    fun renderWallpaperBitmap(context: Context, isLive: Boolean = false): Bitmap {
        val (w, h) = getScreenDimensions(context)
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawToCanvas(context, canvas, w, h, isLive = isLive)
        return bitmap
    }

    fun drawToCanvas(
        context: Context,
        canvas: Canvas,
        width: Int,
        height: Int,
        isLive: Boolean,
    ) {
        val prefs = context.getSharedPreferences(PrayerWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
        val bgMode = prefs.getString(KEY_BG_MODE, "preset") ?: "preset"
        val presetAsset = prefs.getString(KEY_PRESET_ASSET, "assets/images/nature/makkah_twilight.jpg")
            ?: "assets/images/nature/makkah_twilight.jpg"
        val layoutStyle = prefs.getString(KEY_LAYOUT_STYLE, "under_clock") ?: "under_clock"
        val showPrayers = prefs.getBoolean(KEY_SHOW_PRAYERS, true)
        val offsetRatio = prefs.getFloat(KEY_OFFSET_RATIO, 0.27f).coerceIn(0.10f, 0.62f)
        val scrimOpacity = prefs.getFloat(KEY_SCRIM_OPACITY, 0.36f).coerceIn(0.0f, 0.75f)
        val fontScale = prefs.getFloat(KEY_FONT_SCALE, 1.0f).coerceIn(0.75f, 1.35f)
        val manualSeed = prefs.getInt(KEY_MANUAL_SEED, 0)

        // 1. Background image (center-cropped to fill canvas)
        val bgBitmap = loadBackgroundBitmap(context, bgMode, presetAsset, width, height)
        if (bgBitmap != null) {
            drawCenterCrop(canvas, bgBitmap, width, height)
            bgBitmap.recycle()
        } else {
            val fallbackPaint = Paint().apply {
                shader = LinearGradient(
                    0f, 0f, 0f, height.toFloat(),
                    intArrayOf(
                        Color.parseColor("#0D2137"),
                        Color.parseColor("#133A4B"),
                        Color.parseColor("#091520")
                    ),
                    null,
                    Shader.TileMode.CLAMP
                )
            }
            canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), fallbackPaint)
        }

        // 2. Subtle top gradient scrim so white text pops cleanly against sky/clouds
        if (scrimOpacity > 0.01f) {
            val maxAlpha = (scrimOpacity * 255).toInt().coerceIn(0, 210)
            val scrimPaint = Paint().apply {
                shader = LinearGradient(
                    0f, 0f, 0f, height * 0.56f,
                    intArrayOf(
                        Color.argb(maxAlpha, 4, 10, 20),
                        Color.argb((maxAlpha * 0.65f).toInt(), 4, 10, 20),
                        Color.TRANSPARENT
                    ),
                    floatArrayOf(0f, 0.55f, 1f),
                    Shader.TileMode.CLAMP
                )
            }
            canvas.drawRect(0f, 0f, width.toFloat(), height * 0.56f, scrimPaint)
        }

        // 3. Resolve fonts
        val cairoTypeface = loadFlutterTypeface(context, "assets/fonts/Cairo.ttf") ?: Typeface.DEFAULT_BOLD
        val amiriQuranTypeface = loadFlutterTypeface(context, "assets/fonts/AmiriQuran-Regular.ttf")
            ?: loadFlutterTypeface(context, "assets/fonts/Amiri-Regular.ttf")
            ?: Typeface.SERIF
        val amiriTypeface = loadFlutterTypeface(context, "assets/fonts/Amiri-Regular.ttf") ?: amiriQuranTypeface

        // 4. Resolve current hourly LockItem
        val item = resolveCurrentItem(prefs.getString(KEY_ITEMS_JSON, null), manualSeed)

        val sideMargin = width * 0.055f
        val topY = height * offsetRatio
        val shadowColor = Color.argb(175, 0, 0, 0)
        val shadowRadius = width * 0.008f
        val shadowDy = width * 0.0025f

        val nextTwoPrayers = if (showPrayers) {
            resolveNextTwoPrayers(prefs.getString(KEY_PRAYER_SCHEDULE_JSON, null))
        } else {
            emptyList()
        }

        val hasPrayers = showPrayers && nextTwoPrayers.isNotEmpty()
        if (layoutStyle == "xiaomi_top_right") {
            // Leaves top-left completely clear for Xiaomi HyperOS left-aligned clock
            val colLeft = width * 0.48f
            val colWidth = (width - sideMargin - colLeft).toInt().coerceAtLeast(180)

            val headerPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(238, 255, 255, 255)
                typeface = cairoTypeface
                textSize = width * 0.032f * fontScale
                setShadowLayer(shadowRadius, 0f, shadowDy, shadowColor)
            }
            val headerLayout = buildRtlStaticLayout(
                text = item.header,
                paint = headerPaint,
                width = colWidth,
                lineSpacingMult = 1.1f
            )
            canvas.save()
            canvas.translate(colLeft, topY)
            headerLayout.draw(canvas)
            canvas.restore()

            val bodyTopY = topY + headerLayout.height + (width * 0.01f)
            val bodyPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                typeface = if (item.type == "quran") amiriQuranTypeface else amiriTypeface
                textSize = width * 0.038f * fontScale
                setShadowLayer(shadowRadius * 1.2f, 0f, shadowDy, shadowColor)
            }
            val bodyLayout = buildRtlStaticLayout(
                text = item.text,
                paint = bodyPaint,
                width = colWidth,
                lineSpacingMult = 1.25f
            )
            canvas.save()
            canvas.translate(colLeft, bodyTopY)
            bodyLayout.draw(canvas)
            canvas.restore()

            if (hasPrayers) {
                val prayerTopY = bodyTopY + bodyLayout.height + (width * 0.02f)
                drawCompactPrayerSummary(
                    canvas = canvas,
                    prayers = nextTwoPrayers,
                    rightX = width - sideMargin,
                    top = prayerTopY,
                    screenWidth = width,
                    fontScale = fontScale,
                    cairoTypeface = cairoTypeface,
                    isLive = isLive,
                    shadowRadius = shadowRadius,
                    shadowDy = shadowDy,
                    shadowColor = shadowColor,
                )
            }
            return
        }

        val leftColWidth = if (hasPrayers) width * 0.35f else 0f
        val columnGap = if (hasPrayers) width * 0.035f else 0f
        val rightColWidth = (width - sideMargin * 2f - leftColWidth - columnGap).toInt().coerceAtLeast(200)
        val rightColLeft = sideMargin + leftColWidth + columnGap

        // 5. Draw Right Column: Surah header + Ayah/Hadith text (pure crisp white typography)
        val headerPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(238, 255, 255, 255)
            typeface = cairoTypeface
            textSize = width * 0.035f * fontScale
            setShadowLayer(shadowRadius, 0f, shadowDy, shadowColor)
        }

        val headerLayout = buildRtlStaticLayout(
            text = item.header,
            paint = headerPaint,
            width = rightColWidth,
            lineSpacingMult = 1.1f
        )

        canvas.save()
        canvas.translate(rightColLeft, topY)
        headerLayout.draw(canvas)
        canvas.restore()

        val bodyTopY = topY + headerLayout.height + (width * 0.012f)
        val bodyPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            typeface = if (item.type == "quran") amiriQuranTypeface else amiriTypeface
            textSize = width * 0.043f * fontScale
            setShadowLayer(shadowRadius * 1.2f, 0f, shadowDy, shadowColor)
        }

        val bodyLayout = buildRtlStaticLayout(
            text = item.text,
            paint = bodyPaint,
            width = rightColWidth,
            lineSpacingMult = 1.28f
        )

        canvas.save()
        canvas.translate(rightColLeft, bodyTopY)
        bodyLayout.draw(canvas)
        canvas.restore()

        // 6. Draw Left Column: Next 2 Prayers + Icons + Countdown (matches user reference screenshots)
        if (hasPrayers) {
            drawPrayerColumn(
                canvas = canvas,
                prayers = nextTwoPrayers,
                left = sideMargin,
                top = topY + (width * 0.008f),
                colWidth = leftColWidth,
                screenWidth = width,
                fontScale = fontScale,
                cairoTypeface = cairoTypeface,
                isLive = isLive,
                shadowRadius = shadowRadius,
                shadowDy = shadowDy,
                shadowColor = shadowColor,
            )
        }
    }

    private fun drawCompactPrayerSummary(
        canvas: Canvas,
        prayers: List<PrayerEntry>,
        rightX: Float,
        top: Float,
        screenWidth: Int,
        fontScale: Float,
        cairoTypeface: Typeface,
        isLive: Boolean,
        shadowRadius: Float,
        shadowDy: Float,
        shadowColor: Int,
    ) {
        val next = prayers.first()
        val arLocale = Locale("ar")
        val timeFmt = SimpleDateFormat("h:mm a", arLocale)
        val formattedTime = timeFmt.format(Date(next.timeMillis))

        val nowMs = System.currentTimeMillis()
        val totalSeconds = max(0L, next.timeMillis - nowMs) / 1000L
        val h = totalSeconds / 3600L
        val m = (totalSeconds % 3600L) / 60L
        val s = totalSeconds % 60L
        val cd = if (isLive) {
            if (h > 0) String.format(Locale.US, "%d:%02d:%02d", h, m, s)
            else String.format(Locale.US, "%02d:%02d", m, s)
        } else {
            if (h > 0) "متبقي $h س $m د" else "متبقي $m د"
        }

        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(242, 255, 255, 255)
            typeface = cairoTypeface
            textSize = screenWidth * 0.030f * fontScale
            textAlign = Paint.Align.RIGHT
            setShadowLayer(shadowRadius, 0f, shadowDy, shadowColor)
        }
        val line1 = "${next.name} $formattedTime  •  $cd"
        canvas.drawText(line1, rightX, top + textPaint.textSize, textPaint)
    }

    private fun drawPrayerColumn(
        canvas: Canvas,
        prayers: List<PrayerEntry>,
        left: Float,
        top: Float,
        colWidth: Float,
        screenWidth: Int,
        fontScale: Float,
        cairoTypeface: Typeface,
        isLive: Boolean,
        shadowRadius: Float,
        shadowDy: Float,
        shadowColor: Int,
    ) {
        val textSize = screenWidth * 0.032f * fontScale
        val iconSize = textSize * 1.05f
        val rowHeight = textSize * 1.55f

        val prayerTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(242, 255, 255, 255)
            typeface = cairoTypeface
            this.textSize = textSize
            textAlign = Paint.Align.RIGHT
            setShadowLayer(shadowRadius, 0f, shadowDy, shadowColor)
        }

        val iconPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(230, 255, 255, 255)
            style = Paint.Style.STROKE
            strokeWidth = max(2f, screenWidth * 0.0032f)
            strokeCap = Paint.Cap.ROUND
            setShadowLayer(shadowRadius, 0f, shadowDy, shadowColor)
        }

        val arLocale = Locale("ar")
        val timeFmt = SimpleDateFormat("h:mm a", arLocale)

        var currentY = top
        val iconCenterX = left + colWidth - (iconSize * 0.55f)
        val textRightX = iconCenterX - iconSize * 0.9f

        for (p in prayers.take(2)) {
            val formattedTime = timeFmt.format(Date(p.timeMillis))
                .replace("ص", "ص")
                .replace("م", "م")
            val label = "${p.name} $formattedTime"

            val baselineY = currentY + textSize
            canvas.drawText(label, textRightX, baselineY, prayerTextPaint)

            val iconCenterY = currentY + (textSize * 0.62f)
            if (p.key == "maghrib" || p.key == "isha" || p.key == "fajr") {
                drawCrescentIcon(canvas, iconCenterX, iconCenterY, iconSize * 0.45f, iconPaint)
            } else {
                drawSunriseIcon(canvas, iconCenterX, iconCenterY, iconSize * 0.48f, iconPaint)
            }
            currentY += rowHeight
        }

        // Countdown below the 2 prayers
        val nowMs = System.currentTimeMillis()
        val diffMs = max(0L, prayers.first().timeMillis - nowMs)
        val totalSeconds = diffMs / 1000L
        val hours = totalSeconds / 3600L
        val mins = (totalSeconds % 3600L) / 60L
        val secs = totalSeconds % 60L

        val countdownStr = if (isLive) {
            if (hours > 0) {
                String.format(Locale.US, "%d:%02d:%02d", hours, mins, secs)
            } else {
                String.format(Locale.US, "%02d:%02d", mins, secs)
            }
        } else {
            when {
                hours > 0 && mins > 0 -> "المتبقي $hours س $mins د"
                hours > 0 -> "المتبقي $hours س"
                else -> "المتبقي $mins د"
            }
        }

        val countdownPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            typeface = Typeface.create(cairoTypeface, Typeface.BOLD)
            this.textSize = if (isLive) screenWidth * 0.048f * fontScale else screenWidth * 0.032f * fontScale
            textAlign = Paint.Align.RIGHT
            setShadowLayer(shadowRadius * 1.2f, 0f, shadowDy, shadowColor)
        }

        val countdownBaseline = currentY + (countdownPaint.textSize * 1.05f)
        canvas.drawText(countdownStr, iconCenterX + iconSize * 0.35f, countdownBaseline, countdownPaint)
    }

    private fun drawCrescentIcon(canvas: Canvas, cx: Float, cy: Float, r: Float, paint: Paint) {
        val ovalOuter = RectF(cx - r, cy - r, cx + r, cy + r)
        val path = Path().apply {
            addArc(ovalOuter, 40f, 250f)
        }
        canvas.drawPath(path, paint)
        // Small star dot
        val dotPaint = Paint(paint).apply { style = Paint.Style.FILL }
        canvas.drawCircle(cx + r * 0.45f, cy - r * 0.45f, max(1.8f, r * 0.16f), dotPaint)
    }

    private fun drawSunriseIcon(canvas: Canvas, cx: Float, cy: Float, r: Float, paint: Paint) {
        // Horizon line
        canvas.drawLine(cx - r * 1.1f, cy + r * 0.35f, cx + r * 1.1f, cy + r * 0.35f, paint)
        // Half sun arc
        val oval = RectF(cx - r * 0.65f, cy - r * 0.35f, cx + r * 0.65f, cy + r * 0.95f)
        canvas.drawArc(oval, 180f, 180f, false, paint)
        // Top ray
        canvas.drawLine(cx, cy - r * 0.85f, cx, cy - r * 0.55f, paint)
        canvas.drawLine(cx - r * 0.72f, cy - r * 0.48f, cx - r * 0.50f, cy - r * 0.28f, paint)
        canvas.drawLine(cx + r * 0.72f, cy - r * 0.48f, cx + r * 0.50f, cy - r * 0.28f, paint)
    }

    private fun buildRtlStaticLayout(
        text: CharSequence,
        paint: TextPaint,
        width: Int,
        lineSpacingMult: Float,
    ): StaticLayout {
        return StaticLayout.Builder.obtain(text, 0, text.length, paint, width)
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setLineSpacing(0f, lineSpacingMult)
            .setIncludePad(false)
            .build()
    }

    private fun resolveCurrentItem(itemsJson: String?, manualSeed: Int): LockItem {
        try {
            if (!itemsJson.isNullOrBlank()) {
                val arr = JSONArray(itemsJson)
                if (arr.length() > 0) {
                    val hourSlot = (System.currentTimeMillis() / 3_600_000L)
                    val idx = (((hourSlot + manualSeed) % arr.length()) + arr.length()).toInt() % arr.length()
                    val obj = arr.getJSONObject(idx)
                    val type = obj.optString("type", "quran")
                    val text = obj.optString("text", "")
                    val header = if (type == "quran") {
                        val surahName = obj.optString("surahName", "البقرة")
                        val surahId = obj.optInt("surahId", 2)
                        val ayahNum = obj.optInt("ayahNumber", 153)
                        "سورة $surahName $surahId:$ayahNum"
                    } else {
                        obj.optString("source", "حديث نبوي شريف")
                    }
                    if (text.isNotBlank()) {
                        return LockItem(type = type, header = header, text = text)
                    }
                }
            }
        } catch (_: Exception) {}

        return LockItem(
            type = "quran",
            header = "سورة البقرة 2:153",
            text = "يَا أَيُّهَا الَّذِينَ آمَنُوا اسْتَعِينُوا بِالصَّبْرِ وَالصَّلَاةِ ۚ إِنَّ اللَّهَ مَعَ الصَّابِرِينَ",
        )
    }

    private fun resolveNextTwoPrayers(scheduleJson: String?): List<PrayerEntry> {
        val now = System.currentTimeMillis()
        try {
            if (!scheduleJson.isNullOrBlank()) {
                val arr = JSONArray(scheduleJson)
                val upcoming = mutableListOf<PrayerEntry>()
                for (i in 0 until arr.length()) {
                    val obj = arr.getJSONObject(i)
                    val ts = obj.optLong("ts", 0L)
                    if (ts > now) {
                        upcoming.add(
                            PrayerEntry(
                                key = obj.optString("key", "fajr"),
                                name = obj.optString("name", "الصلاة"),
                                timeMillis = ts,
                            )
                        )
                        if (upcoming.size >= 2) break
                    }
                }
                if (upcoming.isNotEmpty()) return upcoming
            }
        } catch (_: Exception) {}
        return emptyList()
    }

    private fun loadFlutterTypeface(context: Context, assetPath: String): Typeface? {
        return try {
            try {
                FlutterInjector.instance().flutterLoader().ensureInitializationComplete(context, null)
                val lookupKey = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(assetPath)
                Typeface.createFromAsset(context.assets, lookupKey)
            } catch (_: Exception) {
                Typeface.createFromAsset(context.assets, "flutter_assets/$assetPath")
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun loadBackgroundBitmap(
        context: Context,
        bgMode: String,
        presetAsset: String,
        targetW: Int,
        targetH: Int,
    ): Bitmap? {
        if (bgMode == "custom") {
            val file = File(context.filesDir, CUSTOM_BG_FILENAME)
            if (file.exists()) {
                decodeSampledFile(file.absolutePath, targetW, targetH)?.let { return it }
            }
        }

        // Try loading preset Flutter asset
        val pathsToTry = mutableListOf<String>()
        try {
            FlutterInjector.instance().flutterLoader().ensureInitializationComplete(context, null)
            pathsToTry.add(FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(presetAsset))
        } catch (_: Exception) {}
        pathsToTry.add("flutter_assets/$presetAsset")

        for (assetKey in pathsToTry) {
            try {
                val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                context.assets.open(assetKey).use { BitmapFactory.decodeStream(it, null, boundsOpts) }
                val decodeOpts = BitmapFactory.Options().apply {
                    inSampleSize = calculateInSampleSize(boundsOpts, targetW, targetH)
                }
                val bmp = context.assets.open(assetKey).use {
                    BitmapFactory.decodeStream(it, null, decodeOpts)
                }
                if (bmp != null) return bmp
            } catch (_: Exception) {}
        }
        return null
    }

    private fun decodeSampledFile(path: String, reqW: Int, reqH: Int): Bitmap? {
        return try {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, opts)
            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = calculateInSampleSize(opts, reqW, reqH)
            }
            BitmapFactory.decodeFile(path, decodeOpts)
        } catch (_: Exception) {
            null
        }
    }

    private fun calculateInSampleSize(opts: BitmapFactory.Options, reqW: Int, reqH: Int): Int {
        val h = opts.outHeight
        val w = opts.outWidth
        var inSampleSize = 1
        if (h > reqH || w > reqW) {
            val halfH = h / 2
            val halfW = w / 2
            while ((halfH / inSampleSize) >= reqH && (halfW / inSampleSize) >= reqW) {
                inSampleSize *= 2
            }
        }
        return max(1, inSampleSize)
    }

    private fun drawCenterCrop(canvas: Canvas, src: Bitmap, destW: Int, destH: Int) {
        val srcRatio = src.width.toFloat() / src.height.toFloat()
        val destRatio = destW.toFloat() / destH.toFloat()
        val srcRect: Rect
        if (srcRatio > destRatio) {
            val cropW = (src.height * destRatio).toInt()
            val left = (src.width - cropW) / 2
            srcRect = Rect(left, 0, left + cropW, src.height)
        } else {
            val cropH = (src.width / destRatio).toInt()
            val top = (src.height - cropH) / 2
            srcRect = Rect(0, top, src.width, top + cropH)
        }
        val destRect = Rect(0, 0, destW, destH)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawBitmap(src, srcRect, destRect, paint)
    }
}

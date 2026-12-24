package com.zakerny.app

import android.app.Activity
import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val WIDGET_CHANNEL = "com.zakerny.app/prayer_widget"
    private val KHATMA_LINK_CHANNEL = "com.zakerny.app/khatma_link"
    private val PICK_LOCK_BG_REQUEST = 9042
    private var pendingPickResult: MethodChannel.Result? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // دعوة الختمة الجماعية: zakerny://khatma/CODE
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, KHATMA_LINK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialUri" -> result.success(intent?.dataString)
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidget" -> {
                    val data = call.arguments as? Map<*, *>
                    if (data != null) {
                        val prefs = getSharedPreferences(PrayerWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
                        val editor = prefs.edit()
                        for ((key, value) in data) {
                            if (key is String && value is String) {
                                editor.putString(key, value)
                            }
                        }
                        editor.apply()
                        PrayerWidgetProvider.updateAllWidgets(this)
                        result.success(true)
                    } else {
                        result.error("INVALID_ARGS", "Widget data is null", null)
                    }
                }
                "getInitialRoute" -> {
                    val route = intent?.getStringExtra("route")
                    intent?.removeExtra("route")
                    result.success(route)
                }
                "saveLockScreenConfig" -> {
                    val data = call.arguments as? Map<*, *>
                    if (data == null) {
                        result.error("INVALID_ARGS", "Config is null", null)
                        return@setMethodCallHandler
                    }
                    val prefs = getSharedPreferences(PrayerWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
                    val editor = prefs.edit()
                    (data["bgMode"] as? String)?.let { editor.putString("lock_bg_mode", it) }
                    (data["presetAsset"] as? String)?.let { editor.putString("lock_preset_asset", it) }
                    (data["layoutStyle"] as? String)?.let { editor.putString("lock_layout_style", it) }
                    (data["showPrayers"] as? Boolean)?.let { editor.putBoolean("lock_show_prayers", it) }
                    (data["verticalOffset"] as? Number)?.let { editor.putFloat("lock_vertical_offset", it.toFloat()) }
                    (data["scrimOpacity"] as? Number)?.let { editor.putFloat("lock_scrim_opacity", it.toFloat()) }
                    (data["fontScale"] as? Number)?.let { editor.putFloat("lock_font_scale", it.toFloat()) }
                    (data["manualSeed"] as? Number)?.let { editor.putInt("lock_manual_seed", it.toInt()) }
                    (data["itemsJson"] as? String)?.let { editor.putString("lock_screen_items_json", it) }
                    (data["autoStaticEnabled"] as? Boolean)?.let {
                        editor.putBoolean(LockScreenWallpaperReceiver.KEY_AUTO_STATIC_ENABLED, it)
                    }
                    editor.apply()

                    val refreshStatic = data["refreshStaticNow"] as? Boolean ?: false
                    if (refreshStatic) {
                        ioExecutor.execute {
                            val ok = LockScreenWallpaperReceiver.applyStaticLockWallpaperNow(applicationContext)
                            if (ok) {
                                LockScreenWallpaperReceiver.scheduleNextHourlyUpdate(applicationContext)
                            }
                            runOnUiThread { result.success(ok) }
                        }
                    } else {
                        result.success(true)
                    }
                }
                "applyLockScreenStaticWallpaper" -> {
                    val prefs = getSharedPreferences(PrayerWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
                    prefs.edit().putBoolean(LockScreenWallpaperReceiver.KEY_AUTO_STATIC_ENABLED, true).apply()
                    ioExecutor.execute {
                        val ok = LockScreenWallpaperReceiver.applyStaticLockWallpaperNow(applicationContext)
                        if (ok) {
                            LockScreenWallpaperReceiver.scheduleNextHourlyUpdate(applicationContext)
                        }
                        runOnUiThread { result.success(ok) }
                    }
                }
                "disableLockScreenAutoUpdate" -> {
                    val prefs = getSharedPreferences(PrayerWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
                    prefs.edit().putBoolean(LockScreenWallpaperReceiver.KEY_AUTO_STATIC_ENABLED, false).apply()
                    LockScreenWallpaperReceiver.cancelHourlyUpdate(applicationContext)
                    result.success(true)
                }
                "openLiveWallpaperChooser" -> {
                    result.success(openLiveWallpaperPicker())
                }
                "pickLockScreenImage" -> {
                    if (pendingPickResult != null) {
                        result.error("BUSY", "Picker already active", null)
                        return@setMethodCallHandler
                    }
                    pendingPickResult = result
                    launchImagePicker()
                }
                "getCustomLockScreenImagePath" -> {
                    val file = File(filesDir, LockScreenRenderer.CUSTOM_BG_FILENAME)
                    result.success(if (file.exists()) file.absolutePath else null)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val linkUri = intent.dataString
        if (linkUri != null) {
            val engine = flutterEngine
            if (engine != null) {
                MethodChannel(engine.dartExecutor.binaryMessenger, KHATMA_LINK_CHANNEL).invokeMethod("onUri", linkUri)
            }
        }
        val route = intent.getStringExtra("route")
        if (route != null) {
            intent.removeExtra("route")
            val engine = flutterEngine
            if (engine != null) {
                MethodChannel(engine.dartExecutor.binaryMessenger, WIDGET_CHANNEL).invokeMethod("onDeepLink", route)
            }
        }
    }

    private fun openLiveWallpaperPicker(): Boolean {
        return try {
            val intent = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER).apply {
                putExtra(
                    WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT,
                    ComponentName(this@MainActivity, LockScreenWallpaperService::class.java)
                )
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                startActivity(Intent(WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER))
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun launchImagePicker() {
        try {
            val pickerIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                    type = "image/*"
                }
            } else {
                Intent(Intent.ACTION_GET_CONTENT).apply {
                    type = "image/*"
                    addCategory(Intent.CATEGORY_OPENABLE)
                }
            }
            @Suppress("DEPRECATION")
            startActivityForResult(pickerIntent, PICK_LOCK_BG_REQUEST)
        } catch (_: Exception) {
            try {
                val fallback = Intent(Intent.ACTION_GET_CONTENT).apply {
                    type = "image/*"
                    addCategory(Intent.CATEGORY_OPENABLE)
                }
                @Suppress("DEPRECATION")
                startActivityForResult(fallback, PICK_LOCK_BG_REQUEST)
            } catch (e: Exception) {
                pendingPickResult?.error("PICKER_FAILED", e.message, null)
                pendingPickResult = null
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_LOCK_BG_REQUEST) {
            val callback = pendingPickResult
            pendingPickResult = null
            if (callback == null) return

            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                callback.success(null)
                return
            }

            ioExecutor.execute {
                val savedPath = copyAndNormalizeImage(uri)
                runOnUiThread { callback.success(savedPath) }
            }
        }
    }

    private fun copyAndNormalizeImage(uri: Uri): String? {
        return try {
            val tempFile = File(cacheDir, "tmp_lock_pick.jpg")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(tempFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null

            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(tempFile.absolutePath, bounds)

            val (screenW, screenH) = LockScreenRenderer.getScreenDimensions(applicationContext)
            var sampleSize = 1
            while ((bounds.outWidth / sampleSize) > screenW * 2 || (bounds.outHeight / sampleSize) > screenH * 2) {
                sampleSize *= 2
            }

            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            var bitmap = BitmapFactory.decodeFile(tempFile.absolutePath, decodeOpts) ?: return null

            val orientation = try {
                ExifInterface(tempFile.absolutePath).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL
                )
            } catch (_: Exception) {
                ExifInterface.ORIENTATION_NORMAL
            }

            val rotationDegrees = when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }

            if (rotationDegrees != 0f) {
                val matrix = Matrix().apply { postRotate(rotationDegrees) }
                val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
                if (rotated != bitmap) {
                    bitmap.recycle()
                    bitmap = rotated
                }
            }

            val destFile = File(filesDir, LockScreenRenderer.CUSTOM_BG_FILENAME)
            FileOutputStream(destFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 92, out)
            }
            bitmap.recycle()
            tempFile.delete()
            destFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }
}

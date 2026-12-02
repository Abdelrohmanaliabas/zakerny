package com.zakerny.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.WallpaperManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.Calendar
import java.util.concurrent.Executors

class LockScreenWallpaperReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        val prefs = context.getSharedPreferences(PrayerWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean(KEY_AUTO_STATIC_ENABLED, false)

        if (!enabled) {
            cancelHourlyUpdate(context)
            return
        }

        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == ACTION_UPDATE_LOCK_WALLPAPER
        ) {
            val pendingResult = goAsync()
            Executors.newSingleThreadExecutor().execute {
                try {
                    applyStaticLockWallpaperNow(context)
                    scheduleNextHourlyUpdate(context)
                } catch (e: Exception) {
                    Log.e(TAG, "Failed hourly lock wallpaper update: ${e.message}", e)
                } finally {
                    pendingResult.finish()
                }
            }
        }
    }

    companion object {
        const val ACTION_UPDATE_LOCK_WALLPAPER = "com.zakerny.app.ACTION_UPDATE_LOCK_WALLPAPER"
        const val KEY_AUTO_STATIC_ENABLED = "lock_auto_static_enabled"
        private const val REQUEST_CODE = 9051
        private const val TAG = "LockWallpaperReceiver"

        fun applyStaticLockWallpaperNow(context: Context): Boolean {
            return try {
                val bmp = LockScreenRenderer.renderWallpaperBitmap(context, isLive = false)
                val wm = WallpaperManager.getInstance(context)
                var wallpaperId = wm.setBitmap(bmp, null, true, WallpaperManager.FLAG_LOCK)
                Log.i(TAG, "FLAG_LOCK setBitmap result id=$wallpaperId")
                if (wallpaperId == 0) {
                    val baos = ByteArrayOutputStream()
                    bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 94, baos)
                    val bais = ByteArrayInputStream(baos.toByteArray())
                    wallpaperId = wm.setStream(bais, null, true, WallpaperManager.FLAG_LOCK)
                    Log.i(TAG, "FLAG_LOCK setStream fallback id=$wallpaperId")
                }
                bmp.recycle()
                wallpaperId > 0
            } catch (e: Exception) {
                Log.e(TAG, "Error setting FLAG_LOCK wallpaper: ${e.message}", e)
                false
            }
        }

        fun scheduleNextHourlyUpdate(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, LockScreenWallpaperReceiver::class.java).apply {
                action = ACTION_UPDATE_LOCK_WALLPAPER
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            // Next top of hour (+10s buffer)
            val nextHour = Calendar.getInstance().apply {
                add(Calendar.HOUR_OF_DAY, 1)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 10)
                set(Calendar.MILLISECOND, 0)
            }

            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !alarmManager.canScheduleExactAlarms()) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        nextHour.timeInMillis,
                        pendingIntent
                    )
                } else {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        nextHour.timeInMillis,
                        pendingIntent
                    )
                }
            } catch (_: SecurityException) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    nextHour.timeInMillis,
                    pendingIntent
                )
            }
        }

        fun cancelHourlyUpdate(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, LockScreenWallpaperReceiver::class.java).apply {
                action = ACTION_UPDATE_LOCK_WALLPAPER
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pendingIntent)
        }
    }
}

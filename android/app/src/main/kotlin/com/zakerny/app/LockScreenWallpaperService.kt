package com.zakerny.app

import android.content.Context
import android.content.SharedPreferences
import android.os.Handler
import android.os.Looper
import android.service.wallpaper.WallpaperService
import android.view.SurfaceHolder

class LockScreenWallpaperService : WallpaperService() {

    override fun onCreateEngine(): Engine = LockScreenEngine()

    inner class LockScreenEngine : Engine(), SharedPreferences.OnSharedPreferenceChangeListener {
        private val handler = Handler(Looper.getMainLooper())
        private var visible = false
        private var surfaceWidth = 0
        private var surfaceHeight = 0

        private val prefs by lazy {
            applicationContext.getSharedPreferences(
                PrayerWidgetProvider.PREFS_NAME,
                Context.MODE_PRIVATE
            )
        }

        private val tickRunnable = object : Runnable {
            override fun run() {
                drawFrame()
                if (visible) {
                    handler.postDelayed(this, 1000L)
                }
            }
        }

        override fun onCreate(surfaceHolder: SurfaceHolder?) {
            super.onCreate(surfaceHolder)
            prefs.registerOnSharedPreferenceChangeListener(this)
        }

        override fun onDestroy() {
            visible = false
            handler.removeCallbacks(tickRunnable)
            try {
                prefs.unregisterOnSharedPreferenceChangeListener(this)
            } catch (_: Exception) {}
            super.onDestroy()
        }

        override fun onSurfaceChanged(
            holder: SurfaceHolder,
            format: Int,
            width: Int,
            height: Int
        ) {
            super.onSurfaceChanged(holder, format, width, height)
            surfaceWidth = width
            surfaceHeight = height
            drawFrame()
        }

        override fun onVisibilityChanged(visible: Boolean) {
            this.visible = visible
            handler.removeCallbacks(tickRunnable)
            if (visible) {
                drawFrame()
                handler.postDelayed(tickRunnable, 1000L)
            }
        }

        override fun onSurfaceDestroyed(holder: SurfaceHolder) {
            super.onSurfaceDestroyed(holder)
            visible = false
            handler.removeCallbacks(tickRunnable)
        }

        override fun onSharedPreferenceChanged(sharedPreferences: SharedPreferences?, key: String?) {
            if (visible) {
                handler.post { drawFrame() }
            }
        }

        private fun drawFrame() {
            val holder = surfaceHolder ?: return
            val w = if (surfaceWidth > 0) surfaceWidth else holder.surfaceFrame.width()
            val h = if (surfaceHeight > 0) surfaceHeight else holder.surfaceFrame.height()
            if (w <= 0 || h <= 0) return

            var canvas: android.graphics.Canvas? = null
            try {
                canvas = holder.lockCanvas()
                if (canvas != null) {
                    LockScreenRenderer.drawToCanvas(
                        context = applicationContext,
                        canvas = canvas,
                        width = w,
                        height = h,
                        isLive = true,
                    )
                }
            } catch (_: Exception) {
            } finally {
                if (canvas != null) {
                    try {
                        holder.unlockCanvasAndPost(canvas)
                    } catch (_: Exception) {}
                }
            }
        }
    }
}

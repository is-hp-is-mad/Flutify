// The way onto the rear display (an activity with `miui.rear.policy`, started
// with a launch display) is adapted from hyperos-neon-pick-tuner
// (rear/RearActivity.kt), MIT License, Copyright (c) 2026 AndreySkyFoxSidorov.
// See THIRD_PARTY_NOTICES.md.
// https://github.com/AndreySkyFoxSidorov/hyperos-neon-pick-tuner

package com.flutify.music.flutify_app.superscreen

import android.app.ActivityOptions
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.Display
import android.view.View
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.lang.ref.WeakReference

/**
 * Super lyrics as a normal activity on the rear display.
 *
 * HyperOS blocks other apps' windows (Presentation, overlays) on the rear
 * display of the Xiaomi 17 / 18 Pro series, but lets an activity start there
 * when it declares the meta-data `miui.rear.policy` = 1 (see
 * AndroidManifest.xml). It is exported, so that it can also be started with
 *
 *     adb shell am start --display 1 \
 *       -n com.flutify.music.flutify_app/.superscreen.RearScreenActivity
 */
class RearScreenActivity : FlutterActivity() {
    companion object {
        private var current: WeakReference<RearScreenActivity>? = null
        private var visible = false

        /** Shown on the rear display and not covered by the system's own page. */
        val isShowing: Boolean
            get() = visible && current?.get()?.isFinishing == false

        /** False when there is nothing to finish. */
        fun finishRunning(): Boolean {
            val activity = current?.get() ?: return false
            activity.finish()
            return true
        }

        /** False if the system refused at once. HyperOS may also abort silently. */
        fun launchOn(context: Context, displayId: Int): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            return try {
                val options = ActivityOptions.makeBasic().setLaunchDisplayId(displayId)
                context.startActivity(
                    Intent(context, RearScreenActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    options.toBundle(),
                )
                true
            } catch (e: Exception) {
                Log.w("RearScreenActivity", "launch on display $displayId refused", e)
                false
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Light the rear panel and keep it on while the lyrics show, also over
        // the lock screen.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        // Draw behind the cameras; the lyrics themselves stay clear of them.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                    } else {
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                    }
            }
        }
        super.onCreate(savedInstanceState)
        // Started without a display (adb): this layout is only for the rear one.
        @Suppress("DEPRECATION")
        if (windowManager.defaultDisplay.displayId == Display.DEFAULT_DISPLAY) {
            finish()
            return
        }
        current = WeakReference(this)
        SuperScreenPlugin.onRearOpened()
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
            View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
            View.SYSTEM_UI_FLAG_FULLSCREEN or
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
    }

    override fun onStart() {
        super.onStart()
        if (current?.get() === this) visible = true
    }

    override fun onStop() {
        if (current?.get() === this) visible = false
        super.onStop()
    }

    override fun onDestroy() {
        val replaced = current?.get().let { it != null && it !== this }
        super.onDestroy()
        if (replaced) return
        current = null
        visible = false
        SuperScreenPlugin.onRearClosed()
    }

    // The engine only draws the lyrics the app sends it, and lives as long as
    // the rear display is in use, not as long as one instance of this activity.
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        SuperScreenPlugin.mirror(context, RearDisplays.REAR_KEY).engine

    override fun shouldDestroyEngineWithHost(): Boolean = false

    // No plugins: they belong to the app's own engine.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) = Unit
}

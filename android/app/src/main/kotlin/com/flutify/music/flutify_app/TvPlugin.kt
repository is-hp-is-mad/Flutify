package com.flutify.music.flutify_app

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.view.KeyEvent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * TVs: tells Dart whether this is one, and keeps the remote control's keys
 * coming to Flutter while a web page is on screen.
 */
object TvPlugin {
    /**
     * A pointer moved with the remote control is on a web page. Once the page
     * has been clicked it holds the system's focus and would swallow the
     * arrow keys, which leaves no way off it.
     */
    private var pointerOnPage = false

    private val remoteKeys = setOf(
        KeyEvent.KEYCODE_DPAD_UP,
        KeyEvent.KEYCODE_DPAD_DOWN,
        KeyEvent.KEYCODE_DPAD_LEFT,
        KeyEvent.KEYCODE_DPAD_RIGHT,
        KeyEvent.KEYCODE_DPAD_CENTER,
    )

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        pointerOnPage = false
        MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/tv")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTv" -> result.success(isTv(app))
                    "pointerOnPage" -> {
                        pointerOnPage = call.arguments == true
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    fun belongsToFlutter(event: KeyEvent): Boolean =
        pointerOnPage && event.keyCode in remoteKeys

    private fun isTv(context: Context): Boolean {
        val modes = context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        if (modes?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) return true
        val features = context.packageManager
        // Boxes sold without Google's services may leave the mode at "normal"
        return features.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            @Suppress("DEPRECATION")
            features.hasSystemFeature(PackageManager.FEATURE_TELEVISION)
    }
}

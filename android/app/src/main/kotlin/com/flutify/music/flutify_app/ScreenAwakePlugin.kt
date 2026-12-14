package com.flutify.music.flutify_app

import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Keep the screen on for lyrics: adds / clears FLAG_KEEP_SCREEN_ON on the
 * activity window.
 * Only applies while the window is visible; in the background or on the lock
 * screen the system turns the screen off as usual, and no WAKE_LOCK
 * permission is needed.
 */
object ScreenAwakePlugin {
    fun register(engine: FlutterEngine, activity: MainActivity) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/screen_awake")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepScreenOn" -> {
                        val on = call.arguments as? Boolean ?: false
                        activity.runOnUiThread {
                            if (on) {
                                activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}

package com.flutify.music.flutify_app

import android.content.Context
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Tells Dart whether touch exploration (a screen reader such as TalkBack) is
 * on, now and whenever it changes.
 *
 * Flutter's own accessibleNavigation flag can't be used for this: it turns on
 * as soon as any accessibility service (password manager, auto-clicker...)
 * reads the screen once, and then stays on.
 */
object ScreenReaderPlugin {
    private var listener: AccessibilityManager.TouchExplorationStateChangeListener? = null

    fun register(engine: FlutterEngine, context: Context) {
        val manager = context.applicationContext
            .getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/screen_reader")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isTouchExplorationEnabled" ->
                    result.success(manager?.isTouchExplorationEnabled ?: false)
                else -> result.notImplemented()
            }
        }
        // The engine outlives the activity, so this runs again for it when the
        // activity is recreated: keep a single listener.
        listener?.let { manager?.removeTouchExplorationStateChangeListener(it) }
        val current = AccessibilityManager.TouchExplorationStateChangeListener { enabled ->
            channel.invokeMethod("touchExplorationChanged", enabled)
        }
        manager?.addTouchExplorationStateChangeListener(current)
        listener = current
    }
}

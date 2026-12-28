package com.flutify.music.flutify_app

import android.app.StatusBarManager
import android.content.ComponentName
import android.graphics.drawable.Icon
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * What Flutify adds to the system outside its own screen: the quick settings
 * tile ([PlaybackTileService]) and the shortcuts on the app icon
 * ([AppShortcuts]).
 */
object AndroidFeaturesPlugin {
    private var engine: FlutterEngine? = null
    private var activity = WeakReference<MainActivity>(null)

    fun register(engine: FlutterEngine, activity: MainActivity) {
        this.activity = WeakReference(activity)
        // The engine outlives the activity (cached by audio_service)
        if (this.engine === engine) return
        this.engine = engine
        val context = activity.applicationContext
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "flutify/android_features").setMethodCallHandler { call, result ->
            when (call.method) {
                "sdk" -> result.success(Build.VERSION.SDK_INT)
                "addTile" -> addTile(result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "flutify/icon_menu").setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    AppShortcuts.update(context, call.arguments as? Map<*, *> ?: emptyMap<Any, Any>())
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Has the system ask whether to add the tile (Android 13+). */
    private fun addTile(result: MethodChannel.Result) {
        val activity = activity.get()
        val manager = activity?.getSystemService(StatusBarManager::class.java)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || manager == null) {
            result.success("failed")
            return
        }
        try {
            manager.requestAddTileService(
                ComponentName(activity, PlaybackTileService::class.java),
                activity.getString(R.string.app_name),
                Icon.createWithResource(activity, R.drawable.ic_stat_music),
                activity.mainExecutor,
            ) { code ->
                result.success(
                    when (code) {
                        StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED -> "added"
                        StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED -> "present"
                        StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED -> "declined"
                        else -> "failed"
                    },
                )
            }
        } catch (_: RuntimeException) {
            result.success("failed")
        }
    }
}

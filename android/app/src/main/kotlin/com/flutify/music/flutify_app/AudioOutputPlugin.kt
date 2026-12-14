package com.flutify.music.flutify_app

import androidx.mediarouter.app.SystemOutputSwitcherDialogController
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Connect "local audio device" (Android): opens the system media output
 * switcher.
 * The system panel applies to every player (ExoPlayer / just_audio) and the
 * system lists the phone speaker, Bluetooth, wired headphones and so on.
 */
object AudioOutputPlugin {
    fun register(engine: FlutterEngine, activity: MainActivity) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/audio_output")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Returns false: this system has no usable output switcher
                    "showSystemOutputSwitcher" -> result.success(
                        runCatching { SystemOutputSwitcherDialogController.showDialog(activity) }
                            .getOrDefault(false)
                    )
                    else -> result.notImplemented()
                }
            }
    }
}

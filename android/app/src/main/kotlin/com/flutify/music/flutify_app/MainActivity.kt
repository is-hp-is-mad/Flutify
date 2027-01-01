package com.flutify.music.flutify_app

import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import android.view.View
import com.flutify.music.flutify_app.superscreen.SuperScreenPlugin
import com.flutify.music.flutify_app.widget.WidgetBridgePlugin
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor

// Required by audio_service: the activity and the background media service
// share the same Flutter engine (notification / lock screen controls)
class MainActivity : AudioServiceActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        val engineId = AudioServicePlugin.getFlutterEngineId()
        FlutterEngineCache.getInstance().get(engineId)?.let { return it }

        val launchArgs = extractLaunchArgs(intent)
        if (launchArgs.isEmpty()) {
            return super.provideFlutterEngine(context)
        }

        // AudioServicePlugin.getFlutterEngine() does not forward Dart
        // entrypoint args, so when launch args are present, create and cache
        // the same engine up front so main(List<String> args) behaves the same
        // on every platform.
        val engine = FlutterEngine(context.applicationContext)
        var route = initialRoute
        if (route == null && shouldHandleDeeplinking()) {
            val data = intent?.data
            if (data != null) {
                route = data.path
                val query = data.query
                if (!query.isNullOrEmpty()) {
                    route = "$route?$query"
                }
            }
        }
        engine.navigationChannel.setInitialRoute(route ?: "/")
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
            launchArgs,
        )
        FlutterEngineCache.getInstance().put(engineId, engine)
        return engine
    }

    private fun extractLaunchArgs(intent: Intent?): List<String> {
        if (intent == null) return emptyList()
        val result = mutableListOf<String>()

        intent.getStringArrayExtra("flutify_args")?.forEach { arg ->
            val trimmed = arg.trim()
            if (trimmed.isNotEmpty()) result.add(trimmed)
        }
        intent.getStringExtra("flutify_args")?.let { raw ->
            raw.trim().split(Regex("\\s+"))
                .filter { it.isNotEmpty() }
                .forEach { result.add(it) }
        }

        @Suppress("DEPRECATION")
        val mockExtra = intent.extras?.get("flutify_mock")
        val wantsMock = when (mockExtra) {
            is Boolean -> mockExtra
            is Number -> mockExtra.toInt() != 0
            is String -> mockExtra.equals("true", ignoreCase = true) || mockExtra == "1"
            else -> false
        }
        if (wantsMock && "--mock" !in result) {
            result.add("--mock")
        }

        intent.getStringExtra("flutify_e2e")?.trim()?.let { dir ->
            if (dir.isNotEmpty()) {
                result.add("--self-test-e2e=$dir")
            }
        }
        return result
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Native Android DRM playback engine (WebView EME is unusable on some
        // devices, so use ExoPlayer + MediaDrm)
        NativeDrmPlugin.register(flutterEngine, this)
        UpdatePlugin.register(flutterEngine, this)
        // Lyrics outside the app: Flyme status bar lyrics, Bluetooth (car)
        // media info replaced with lyrics
        LyricBridgePlugin.register(flutterEngine, this)
        AudioOutputPlugin.register(flutterEngine, this)
        // Custom feature "keep screen on for lyrics"
        ScreenAwakePlugin.register(flutterEngine, this)
        // Screen reader state: the player keeps its controls open for it
        ScreenReaderPlugin.register(flutterEngine, applicationContext)
        // TVs: remote control instead of a touch screen
        TvPlugin.register(flutterEngine, this)
        // Super lyrics on external displays and on Xiaomi's rear display
        SuperScreenPlugin.register(flutterEngine, this)
        // "Restart" on the startup failure page: kills the whole process and
        // reopens (swiping away and reopening does not help when the cached
        // engine is stuck)
        AppRestartPlugin.register(flutterEngine, this)
        // spotify: / open.spotify.com links opened from the system
        SpotifyLinkPlugin.register(flutterEngine, this)
        // Quick settings tile and app icon shortcuts
        AndroidFeaturesPlugin.register(flutterEngine, this)
        // Home-screen widgets: Dart playback state -> WidgetStateStore ->
        // refresh Now Playing
        WidgetBridgePlugin.register(flutterEngine, applicationContext)
        // Animated video in the artist page header: ExoPlayer draws into a
        // Flutter texture
        MotionVideoPlugin.register(flutterEngine, this)
        // User-accessible log and debug audio directory (Download/Flutify/logs)
        LogStoragePlugin.register(flutterEngine, this)
        if (!flutterEngine.plugins.has(AppleMusicBackgroundPlugin::class.java)) {
            flutterEngine.plugins.add(AppleMusicBackgroundPlugin())
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (TvPlugin.belongsToFlutter(event)) {
            val flutter = findViewById<View>(FLUTTER_VIEW_ID)
            if (flutter != null && !flutter.isFocused) {
                return flutter.dispatchKeyEvent(event)
            }
        }
        return super.dispatchKeyEvent(event)
    }

    // singleTask: links opened while already running land here instead of
    // opening a second screen
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        SpotifyLinkPlugin.consume(this, intent)
    }
}

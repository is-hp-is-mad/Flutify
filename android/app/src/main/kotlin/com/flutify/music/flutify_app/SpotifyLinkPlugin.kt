package com.flutify.music.flutify_app

import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * `spotify:` / `open.spotify.com` links opened from the system, and the
 * `flutify:` commands of the app shortcuts and the quick settings tile, and
 * the `flutify-tv:` sign-in for a TV (same channel name as on Windows,
 * `flutify/protocol`).
 *
 * - `initialLink`: the link in the launch Intent; once Dart has fetched it,
 *   Dart counts as ready;
 * - new Intents received while running (singleTask -> onNewIntent) are pushed
 *   as `openLink`; they are held until Dart is ready.
 * "Set as default" is handled by the system's "open with" chooser, so no
 * status / setDefault is provided here.
 */
object SpotifyLinkPlugin {
    private var channel: MethodChannel? = null
    private var pending: String? = null
    private var dartReady = false
    private var engine: FlutterEngine? = null

    fun register(engine: FlutterEngine, activity: MainActivity) {
        // The engine is cached by audio_service and shared with the
        // background media service: when the activity is recreated (exited
        // with Back and reopened) the engine stays the same and the Dart main
        // UI is still there and will not fetch initialLink again, so "ready"
        // is reset only when a new engine is used
        if (this.engine !== engine) {
            this.engine = engine
            dartReady = false
        }
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/protocol").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "initialLink" -> {
                        result.success(pending ?: "")
                        pending = null
                        dartReady = true
                    }
                    else -> result.notImplemented()
                }
            }
        }
        consume(activity, activity.intent)
    }

    /**
     * Handles one Intent: takes the link out and then clears it from the
     * Intent, so it does not replay when the activity is recreated or
     * reopened from recents.
     */
    fun consume(activity: MainActivity, intent: Intent?) {
        if (intent == null || intent.action != Intent.ACTION_VIEW) return
        // Reopening from recents carries the original Intent: not a new tap
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val link = intent.dataString?.takeIf { isLink(it) } ?: return
        activity.intent = Intent(intent).apply { data = null }
        deliver(link)
    }

    private fun deliver(link: String) {
        val target = channel
        if (!dartReady || target == null) {
            pending = link
            return
        }
        target.invokeMethod("openLink", link)
    }

    private fun isLink(link: String): Boolean =
        link.startsWith("flutify:") || link.startsWith("flutify-tv:") ||
            link.startsWith("spotify:", ignoreCase = true) ||
            Regex("^https?://(open|play)\\.spotify\\.com/", RegexOption.IGNORE_CASE).containsMatchIn(link)
}

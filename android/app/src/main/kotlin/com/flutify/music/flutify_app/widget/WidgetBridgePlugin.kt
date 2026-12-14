package com.flutify.music.flutify_app.widget

import android.app.LocaleManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.LocaleList
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume

/**
 * Dart <-> native widget channel (channel `flutify/widget_bridge`).
 *
 * Dart -> native: "update" track + playback state, "queue" source name + up
 * next list, "clear" to reset, "requestPin" to add a widget style to the home
 * screen from inside the app, "setLocale" to sync the in-app language to the
 * system per-app language.
 * All writes are handled serially in arrival order: the cover is first
 * decoded into [ArtworkCache], then the state is written and all widgets are
 * refreshed, so the cover is ready at composition time and an older state
 * arriving later can never overwrite a newer one.
 *
 * Native -> Dart: "playQueueItem" when a row in the up next list is tapped.
 */
object WidgetBridgePlugin {
    private var channel: MethodChannel? = null
    private var engine: FlutterEngine? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val writes = Channel<suspend () -> Unit>(Channel.UNLIMITED)

    init {
        scope.launch {
            for (write in writes) runCatching { write() }
        }
    }

    fun register(engine: FlutterEngine, context: Context) {
        // The engine is cached by audio_service: it stays the same when the
        // activity is recreated, so the channel is rebuilt only for a new
        // engine
        if (this.engine === engine) return
        this.engine = engine
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/widget_bridge").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        val args = call.arguments as? Map<*, *>
                        enqueue(context) { current -> applyUpdate(current, args) }
                        result.success(null)
                    }
                    "queue" -> {
                        val args = call.arguments as? Map<*, *>
                        enqueue(context) { current -> applyQueue(current, args) }
                        result.success(null)
                    }
                    "clear" -> {
                        writes.trySend {
                            WidgetStateStore.clear(context)
                            FlutifyWidgets.refreshAll(context)
                        }
                        result.success(null)
                    }
                    "requestPin" -> result.success(requestPin(context, call.arguments as? String))
                    "setLocale" -> {
                        setLocale(context, call.arguments as? String)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    /**
     * Asks the launcher to add a [style] widget and returns whether the
     * launcher accepted the request (the system / launcher then shows a dialog
     * for the user to confirm).
     *
     * An alternative to the widget list (in HyperOS, classic widgets are
     * hidden in the hard-to-find "Android widgets" section at the bottom of
     * the list).
     * The HyperOS launcher shows a confirmation dialog right away for
     * non-miuiWidget components.
     */
    private fun requestPin(context: Context, style: String?): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val receiver = when (style) {
            "nowPlaying" -> NowPlayingWidgetReceiver::class.java
            "albumCard" -> AlbumCardWidgetReceiver::class.java
            "cover" -> CoverWidgetReceiver::class.java
            "upNext" -> UpNextWidgetReceiver::class.java
            else -> return false
        }
        val manager = context.getSystemService(AppWidgetManager::class.java) ?: return false
        if (!manager.isRequestPinAppWidgetSupported) return false
        return runCatching {
            manager.requestPinAppWidget(ComponentName(context, receiver), null, null)
        }.getOrDefault(false)
    }

    /**
     * In-app language (set on the Flutter side, Simplified Chinese by default)
     * -> the system per-app language; an empty [tag] means follow the system.
     *
     * Widget text ("From xx", "Up next" and so on) is loaded from Android
     * resources in this process; without syncing, the widgets would be in
     * English when the system is English, out of step with the app. Below
     * Android 13 there is no per-app language, so the system language stays.
     * MainActivity declares configChanges=locale, so switching does not
     * recreate the UI.
     */
    private fun setLocale(context: Context, tag: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val manager = context.getSystemService(LocaleManager::class.java) ?: return
        val target = if (tag.isNullOrEmpty()) LocaleList.getEmptyLocaleList() else LocaleList.forLanguageTags(tag)
        if (manager.applicationLocales == target) return
        manager.applicationLocales = target
        writes.trySend {
            // Redraw once the new locale config reaches this process
            delay(800)
            FlutifyWidgets.refreshAll(context)
        }
    }

    /**
     * Asks Dart to play item [index] of the up next list; returns false if
     * Dart is not ready, refuses, or does not answer within 2 seconds.
     */
    suspend fun playQueueItem(index: Int, trackId: String): Boolean {
        val ch = channel ?: return false
        return withTimeoutOrNull(2_000L) {
            withContext(Dispatchers.Main) {
                suspendCancellableCoroutine { cont ->
                    ch.invokeMethod(
                        "playQueueItem",
                        mapOf("index" to index, "id" to trackId),
                        object : MethodChannel.Result {
                            override fun success(result: Any?) {
                                if (cont.isActive) cont.resume(result == true)
                            }

                            override fun error(code: String, message: String?, details: Any?) {
                                if (cont.isActive) cont.resume(false)
                            }

                            override fun notImplemented() {
                                if (cont.isActive) cont.resume(false)
                            }
                        },
                    )
                }
            }
        } ?: false
    }

    private fun enqueue(context: Context, transform: (WidgetState) -> WidgetState) {
        writes.trySend {
            val next = transform(WidgetStateStore.current(context))
            ArtworkCache.load(next.coverPath)
            WidgetStateStore.update(context) { transform(it) }
            FlutifyWidgets.refreshAll(context)
        }
    }

    private fun applyUpdate(current: WidgetState, map: Map<*, *>?): WidgetState {
        if (map == null) return current.copy(updatedAt = System.currentTimeMillis())
        fun str(key: String): String = (map[key] as? String).orEmpty()
        val id = str("id")
        val sameTrack = id == current.id
        return current.copy(
            id = id,
            title = str("title"),
            artist = str("artist"),
            album = str("album"),
            durationMs = (map["durationMs"] as? Number)?.toLong() ?: 0L,
            isPlaying = map["isPlaying"] as? Boolean ?: false,
            isBuffering = map["isBuffering"] as? Boolean ?: false,
            coverPath = (map["coverPath"] as? String)?.takeIf { it.isNotEmpty() },
            updatedAt = System.currentTimeMillis(),
            // When advancing to the next track in order, drop it from "Up
            // next" first; the full list is corrected by the next queue push
            queue = if (!sameTrack && current.queue.firstOrNull()?.id == id) current.queue.drop(1) else current.queue,
        )
    }

    private fun applyQueue(current: WidgetState, map: Map<*, *>?): WidgetState {
        val items = (map?.get("items") as? List<*>).orEmpty().mapNotNull { raw ->
            val item = raw as? Map<*, *> ?: return@mapNotNull null
            QueueItem(
                id = (item["id"] as? String).orEmpty(),
                title = (item["title"] as? String).orEmpty(),
                artist = (item["artist"] as? String).orEmpty(),
            )
        }
        return current.copy(contextName = (map?.get("context") as? String).orEmpty(), queue = items)
    }
}

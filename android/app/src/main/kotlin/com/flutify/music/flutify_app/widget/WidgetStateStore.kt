package com.flutify.music.flutify_app.widget

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONArray
import org.json.JSONObject

/** One item in the up next list (just enough for one widget row). */
data class QueueItem(val id: String, val title: String, val artist: String)

/**
 * Playback state snapshot for the home-screen widgets (pushed from the Dart
 * side via WidgetBridgePlugin).
 */
data class WidgetState(
    val id: String = "",
    val title: String = "",
    val artist: String = "",
    val album: String = "",
    val durationMs: Long = 0L,
    val isPlaying: Boolean = false,
    val isBuffering: Boolean = false,
    val coverPath: String? = null,
    val updatedAt: Long = 0L,
    /** "From xx": name of the playlist / album being played; may be empty. */
    val contextName: String = "",
    /**
     * The next few tracks (user queue first); empty during remote playback.
     */
    val queue: List<QueueItem> = emptyList(),
) {
    val hasTrack: Boolean get() = id.isNotEmpty() && title.isNotEmpty()

    /**
     * The play button shows "pause": playing or buffering (same as the system
     * media card).
     */
    val showsPause: Boolean get() = isPlaying || isBuffering

    /**
     * Same as Apple Music: a playing state with no push for 8 minutes counts
     * as paused (the process was reclaimed, leaving a false playing state).
     */
    fun withPauseTimeout(now: Long = System.currentTimeMillis()): WidgetState =
        if (isPlaying && now - updatedAt > WidgetStateStore.PAUSE_TIMEOUT_MS) {
            copy(isPlaying = false, isBuffering = false)
        } else {
            this
        }
}

/**
 * State is written twice: SharedPreferences for restoring after a process
 * restart, StateFlow for live recomposition within a widget session.
 *
 * A Glance session stays alive for a while after a tap / refresh, during
 * which updateAll only triggers recomposition and does not re-run
 * provideGlance, so the composition must subscribe to [flow] instead of
 * reading a snapshot once in provideGlance.
 */
object WidgetStateStore {
    private const val FILE = "flutify_widget"
    const val PAUSE_TIMEOUT_MS = 480_000L

    @Volatile
    private var state: MutableStateFlow<WidgetState>? = null

    fun flow(context: Context): StateFlow<WidgetState> = holder(context)

    fun current(context: Context): WidgetState = holder(context).value

    fun write(context: Context, value: WidgetState) {
        update(context) { value }
    }

    /**
     * Read-modify-write (optimistic updates, queue-only changes, etc.) so
     * other fields are not overwritten.
     */
    fun update(context: Context, transform: (WidgetState) -> WidgetState): WidgetState {
        val flow = holder(context)
        val next = synchronized(this) {
            transform(flow.value).also { flow.value = it }
        }
        persist(context, next)
        return next
    }

    fun clear(context: Context) {
        holder(context).value = WidgetState()
        prefs(context).edit().clear().apply()
    }

    private fun holder(context: Context): MutableStateFlow<WidgetState> =
        state ?: synchronized(this) {
            state ?: MutableStateFlow(load(context)).also { state = it }
        }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    private fun persist(context: Context, s: WidgetState) {
        prefs(context).edit()
            .putString("id", s.id)
            .putString("title", s.title)
            .putString("artist", s.artist)
            .putString("album", s.album)
            .putLong("durationMs", s.durationMs)
            .putBoolean("isPlaying", s.isPlaying)
            .putBoolean("isBuffering", s.isBuffering)
            .putString("coverPath", s.coverPath)
            .putLong("updatedAt", s.updatedAt)
            .putString("contextName", s.contextName)
            .putString("queue", encodeQueue(s.queue))
            .apply()
    }

    private fun load(context: Context): WidgetState {
        val p = prefs(context)
        return WidgetState(
            id = p.getString("id", "") ?: "",
            title = p.getString("title", "") ?: "",
            artist = p.getString("artist", "") ?: "",
            album = p.getString("album", "") ?: "",
            durationMs = p.getLong("durationMs", 0L),
            isPlaying = p.getBoolean("isPlaying", false),
            isBuffering = p.getBoolean("isBuffering", false),
            coverPath = p.getString("coverPath", null),
            updatedAt = p.getLong("updatedAt", 0L),
            contextName = p.getString("contextName", "") ?: "",
            queue = decodeQueue(p.getString("queue", null)),
        )
    }

    private fun encodeQueue(queue: List<QueueItem>): String = JSONArray().apply {
        queue.forEach {
            put(JSONObject().put("id", it.id).put("title", it.title).put("artist", it.artist))
        }
    }.toString()

    private fun decodeQueue(raw: String?): List<QueueItem> {
        if (raw.isNullOrEmpty()) return emptyList()
        return runCatching {
            val array = JSONArray(raw)
            List(array.length()) { i ->
                val o = array.getJSONObject(i)
                QueueItem(o.optString("id"), o.optString("title"), o.optString("artist"))
            }
        }.getOrDefault(emptyList())
    }
}

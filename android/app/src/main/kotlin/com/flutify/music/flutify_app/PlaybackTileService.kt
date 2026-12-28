package com.flutify.music.flutify_app

import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import com.flutify.music.flutify_app.widget.FlutifyWidgets
import com.flutify.music.flutify_app.widget.MediaKeyDispatcher
import com.flutify.music.flutify_app.widget.WidgetState
import com.flutify.music.flutify_app.widget.WidgetStateStore
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngineCache
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Quick settings tile: shows the current track, and a tap plays or pauses it.
 * It reads the same state as the home-screen widgets.
 *
 * It exists only where the person adds it, so removing the tile is its switch.
 */
class PlaybackTileService : TileService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var updates: Job? = null

    override fun onStartListening() {
        updates?.cancel()
        updates = scope.launch {
            WidgetStateStore.flow(this@PlaybackTileService).collect { show(it.withPauseTimeout()) }
        }
    }

    override fun onStopListening() {
        updates?.cancel()
        updates = null
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    override fun onClick() {
        val state = WidgetStateStore.current(this).withPauseTimeout()
        if (!state.hasTrack || !engineRunning()) {
            // Nothing in this process can play yet: open the app, and continue
            // from there if there is something to continue
            open(if (state.hasTrack) "flutify:resume" else null)
            return
        }
        // Same order as the widget's button: the tile changes at once, and the
        // real state from Dart always comes after it
        WidgetStateStore.update(this) {
            it.copy(isPlaying = !state.showsPause, isBuffering = false, updatedAt = System.currentTimeMillis())
        }
        MediaKeyDispatcher.playPause(this)
        scope.launch { FlutifyWidgets.refreshAll(applicationContext) }
    }

    private fun engineRunning(): Boolean =
        FlutterEngineCache.getInstance().contains(AudioServicePlugin.getFlutterEngineId())

    private fun show(state: WidgetState) {
        val tile = qsTile ?: return
        tile.state = if (state.hasTrack && state.showsPause) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        val artist = state.artist.ifEmpty { getString(R.string.app_name) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.label = if (state.hasTrack) state.title else getString(R.string.app_name)
            tile.subtitle = if (state.hasTrack) artist else getString(R.string.widget_empty_hint)
        } else {
            tile.label = if (state.hasTrack) "${state.title} - $artist" else getString(R.string.app_name)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            tile.stateDescription = getString(R.string.widget_cd_play_pause)
        }
        tile.updateTile()
    }

    private fun open(link: String?) {
        if (isLocked) {
            unlockAndRun { start(link) }
        } else {
            start(link)
        }
    }

    @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
    private fun start(link: String?) {
        val intent = if (link == null) {
            packageManager.getLaunchIntentForPackage(packageName) ?: return
        } else {
            Intent(Intent.ACTION_VIEW, Uri.parse(link), this, MainActivity::class.java)
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(
                PendingIntent.getActivity(
                    this,
                    0,
                    intent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
        } else {
            startActivityAndCollapse(intent)
        }
    }
}

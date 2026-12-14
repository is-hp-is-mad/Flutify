package com.flutify.music.flutify_app.widget.actions

import android.content.Context
import android.content.Intent
import androidx.glance.GlanceId
import androidx.glance.action.ActionParameters
import androidx.glance.appwidget.action.ActionCallback
import com.flutify.music.flutify_app.widget.FlutifyWidgets
import com.flutify.music.flutify_app.widget.MediaKeyDispatcher
import com.flutify.music.flutify_app.widget.WidgetBridgePlugin
import com.flutify.music.flutify_app.widget.WidgetStateStore

/**
 * Play / pause: flips the icon optimistically before sending the media key,
 * so a tap gets instant feedback; the real state is corrected by the next
 * Dart push (with the 8-minute timeout as the fallback if the process is
 * killed).
 */
class PlayPauseAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val state = WidgetStateStore.current(context).withPauseTimeout()
        if (state.hasTrack) {
            val pausing = state.showsPause
            WidgetStateStore.update(context) {
                it.copy(isPlaying = !pausing, isBuffering = false, updatedAt = System.currentTimeMillis())
            }
        }
        // Commit the optimistic state before sending the key: Dart's real
        // push is always ordered after it, so it cannot be overwritten by it
        MediaKeyDispatcher.playPause(context)
        if (state.hasTrack) FlutifyWidgets.refreshAll(context)
    }
}

class NextAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        MediaKeyDispatcher.next(context)
    }
}

class PreviousAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        MediaKeyDispatcher.previous(context)
    }
}

/**
 * Tapping the cover / title / empty state returns to the app (same as tapping
 * the launcher icon; singleTask reuses the existing screen).
 */
class OpenAppAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        openApp(context)
    }
}

/**
 * Tapping a row in the up next list: if the app is running, Dart jumps
 * straight to that track (with a track id check in case the queue changed);
 * if the process is not up or Dart refuses, the app is opened instead.
 */
class PlayQueueItemAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val index = parameters[IndexKey] ?: return
        val trackId = parameters[TrackIdKey] ?: return
        if (!WidgetBridgePlugin.playQueueItem(index, trackId)) openApp(context)
    }

    companion object {
        val IndexKey = ActionParameters.Key<Int>("queueIndex")
        val TrackIdKey = ActionParameters.Key<String>("queueTrackId")
    }
}

private fun openApp(context: Context) {
    val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    } ?: return
    context.startActivity(intent)
}

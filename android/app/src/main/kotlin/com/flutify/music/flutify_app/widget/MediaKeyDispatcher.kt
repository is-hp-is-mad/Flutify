package com.flutify.music.flutify_app.widget

import android.content.Context
import android.content.Intent
import android.view.KeyEvent

/**
 * Playback controls = simulated Bluetooth headset buttons: sends media button
 * broadcasts to audio_service's exported MediaButtonReceiver.
 * Targeted explicitly with setClassName to avoid Chinese ROMs throttling
 * implicit broadcasts; if the process is dead, the broadcast starts the app
 * process first.
 */
object MediaKeyDispatcher {
    fun playPause(context: Context) = send(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)

    fun next(context: Context) = send(context, KeyEvent.KEYCODE_MEDIA_NEXT)

    fun previous(context: Context) = send(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS)

    fun send(context: Context, keyCode: Int) {
        dispatch(context, KeyEvent.ACTION_DOWN, keyCode)
        dispatch(context, KeyEvent.ACTION_UP, keyCode)
    }

    private fun dispatch(context: Context, action: Int, keyCode: Int) {
        val intent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            setClassName(context, "com.ryanheise.audioservice.MediaButtonReceiver")
            putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(action, keyCode))
        }
        context.sendBroadcast(intent)
    }
}

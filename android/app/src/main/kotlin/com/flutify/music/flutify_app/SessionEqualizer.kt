package com.flutify.music.flutify_app

import android.media.audiofx.Equalizer
import android.util.Log

/// The system's equalizer on the audio session of the other player (podcasts,
/// files), which has no place for a processor of our own. Its bands depend on
/// the phone. Only exists while the equalizer is on.
class SessionEqualizer {
    private var session = 0
    private var effect: Equalizer? = null

    fun set(session: Int?, curve: Map<String, Any?>?) {
        if (session != this.session || curve == null) {
            effect?.release()
            effect = null
        }
        this.session = session ?: 0
        if (curve == null || this.session == 0) return
        try {
            val shape = EqualizerShape.of(curve)
            val equalizer = effect ?: Equalizer(0, this.session).also { effect = it }
            val (low, high) = equalizer.bandLevelRange.map { it.toInt() }
            for (band in 0 until equalizer.numberOfBands) {
                val center = equalizer.getCenterFreq(band.toShort()) / 1000.0
                val level = Math.round(shape.at(center) * 100).toInt().coerceIn(low, high)
                equalizer.setBandLevel(band.toShort(), level.toShort())
            }
            equalizer.enabled = true
        } catch (e: RuntimeException) {
            // Some phones have none, or keep it for an app of their own
            Log.w("SessionEqualizer", "not available", e)
            effect?.release()
            effect = null
        }
    }
}

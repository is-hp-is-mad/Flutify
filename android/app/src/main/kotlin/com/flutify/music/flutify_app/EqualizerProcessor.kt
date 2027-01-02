package com.flutify.music.flutify_app

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import java.nio.ByteBuffer

/// The equalizer in the sound path of the native player. Always in place, and
/// hands the sound on untouched while it is off, so that turning it on is heard
/// at once.
class EqualizerProcessor : BaseAudioProcessor() {
    /// Written on the main thread, read on the playback thread.
    @Volatile
    private var shape: EqualizerShape? = null
    private var applied: EqualizerShape? = null
    private var dsp: EqualizerDsp? = null

    /// `EqualizerCurve.toJson()`; null turns it off.
    fun set(curve: Map<String, Any?>?) {
        shape = curve?.let {
            fun numbers(key: String) =
                (it[key] as List<*>).map { n -> (n as Number).toDouble() }.toDoubleArray()
            EqualizerShape(
                frequencies = numbers("frequencies"),
                gains = numbers("gains"),
                q = (it["q"] as Number).toDouble(),
                preamp = (it["preamp"] as Number).toDouble(),
            )
        }
    }

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat =
        if (inputAudioFormat.encoding == C.ENCODING_PCM_16BIT) inputAudioFormat
        else AudioProcessor.AudioFormat.NOT_SET

    override fun queueInput(inputBuffer: ByteBuffer) {
        val size = inputBuffer.remaining()
        if (size == 0) return
        val output = replaceOutputBuffer(size)
        val dsp = dsp
        val wanted = shape
        if (dsp != null && wanted !== applied) {
            applied = wanted
            dsp.set(wanted)
        }
        if (dsp == null || dsp.idle) {
            output.put(inputBuffer)
        } else {
            dsp.process(size / 2, { inputBuffer.short }, { output.putShort(it) })
        }
        output.flip()
    }

    override fun onFlush(streamMetadata: AudioProcessor.StreamMetadata) {
        val format = inputAudioFormat
        if (format.sampleRate <= 0 || format.channelCount <= 0) return
        val wanted = shape
        dsp = EqualizerDsp(format.sampleRate, format.channelCount).also { it.set(wanted, glide = false) }
        applied = wanted
    }

    override fun onReset() {
        dsp = null
        applied = null
    }
}

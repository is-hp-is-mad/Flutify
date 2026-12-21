package com.flutify.music.flutify_app

import android.os.SystemClock
import androidx.media3.common.C
import androidx.media3.common.MimeTypes
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.sqrt

/// Lyrics background rhythm: turns mono PCM into one (beat, energy) pair every
/// ~20 ms. A line-by-line port of windows/runner/rhythm_analyzer.h (see the
/// comments there), so both platforms pulse on the same beats.
class RhythmAnalyzer {
    class Hop {
        var beat = 0f
        var energy = 0f
        var audible = false
    }

    private var sampleRate = 44100
    private var hopLength = 882
    private var hopSeconds = 0.02f
    private var lowpassCoefficient = 0f
    private var peakDecay = 0f
    private var meanAlpha = 0f
    private var count = 0
    private var lowpass = 0f
    private var sumBass = 0f
    private var sumFull = 0f
    private var bassPeak = 0f
    private var fullPeak = 0f
    private var previousBass = 0f
    private var previousFull = 0f
    private var fluxMean = 0f
    private var fluxVariance = 0f
    private var sinceBeat = 0f
    private var warmupHops = 25
    private var energy = 0f

    fun reset(rate: Int) {
        sampleRate = max(8000, rate)
        hopLength = sampleRate / 50
        hopSeconds = hopLength.toFloat() / sampleRate
        lowpassCoefficient = (1.0 - exp(-2.0 * Math.PI * 150.0 / sampleRate)).toFloat()
        peakDecay = exp(-hopSeconds / 6f)
        meanAlpha = 1f - exp(-hopSeconds / 0.8f)
        count = 0; lowpass = 0f; sumBass = 0f; sumFull = 0f
        bassPeak = 0f; fullPeak = 0f; previousBass = 0f; previousFull = 0f
        fluxMean = 0f; fluxVariance = 0f; sinceBeat = 0f; energy = 0f
        // The peaks start at zero, so the first audible hops always look like
        // a huge onset: learn the level for half a second first.
        warmupHops = 25
    }

    /// Feeds one mono sample in [-1, 1]; returns true and fills [out] when a
    /// hop completes.
    fun push(sample: Float, out: Hop): Boolean {
        lowpass += lowpassCoefficient * (sample - lowpass)
        sumBass += lowpass * lowpass
        sumFull += sample * sample
        if (++count < hopLength) return false
        val bass = sqrt(sumBass / count)
        val full = sqrt(sumFull / count)
        count = 0; sumBass = 0f; sumFull = 0f

        bassPeak = max(bass, bassPeak * peakDecay)
        fullPeak = max(full, fullPeak * peakDecay)
        val b = bass / max(bassPeak, 1e-3f)
        val f = full / max(fullPeak, 1e-3f)
        val flux = 0.75f * max(0f, b - previousBass) + 0.25f * max(0f, f - previousFull)
        previousBass = b
        previousFull = f

        val audible = full > 0.003f
        val deviation = sqrt(max(fluxVariance, 0f))
        val threshold = fluxMean + 1.6f * deviation + 0.07f
        sinceBeat += hopSeconds
        var beat = 0f
        if (warmupHops > 0) {
            warmupHops--
        } else if (audible && flux > threshold && sinceBeat >= 0.3f) {
            beat = (0.45f + (flux - threshold) / (3 * deviation + 0.08f)).coerceIn(0.45f, 1f)
            sinceBeat = 0f
        }
        val delta = flux - fluxMean
        fluxMean += meanAlpha * delta
        fluxVariance += meanAlpha * (delta * delta - fluxVariance)

        val target = if (audible) f else 0f
        energy += (target - energy) * if (target > energy) 0.5f else 0.08f

        out.beat = beat
        out.energy = energy.coerceIn(0f, 1f)
        out.audible = audible
        return true
    }
}

/// Shared between the playback thread (writer, [RhythmTapAudioSink]) and the
/// lyrics background's render thread (reader, [sample]).
///
/// The sink sees decoded PCM before it reaches AudioTrack, i.e. ahead of what
/// is heard. Every hop is stored with its media timestamp, and [sample] only
/// releases hops up to the position the sink itself reports as audible, so the
/// background pulses with the sound rather than a buffer ahead of it.
///
/// Nothing is analysed unless a lyrics background with rhythm turned on is
/// alive ([acquire] / [release]).
object RhythmTap {
    private const val CAPACITY = 512

    @Volatile
    var enabled = false
        private set
    private var holders = 0

    private val lock = Any()
    private val times = LongArray(CAPACITY)
    private val beats = FloatArray(CAPACITY)
    private val energies = FloatArray(CAPACITY)
    private var head = 0
    private var size = 0
    private var positionUs = C.TIME_UNSET
    private var positionAtMs = 0L
    private var playing = false
    private var consumedUs = Long.MIN_VALUE
    private var lastEnergy = 0f

    /// Result of [sample]; reused by the caller.
    class Sample {
        var beat = 0f
        var energy = 0f
        var live = false
    }

    @Synchronized
    fun acquire() {
        holders++
        enabled = true
    }

    @Synchronized
    fun release() {
        holders = max(0, holders - 1)
        enabled = holders > 0
        if (!enabled) clear()
    }

    fun clear() {
        synchronized(lock) {
            size = 0
            head = 0
            consumedUs = Long.MIN_VALUE
            lastEnergy = 0f
            // After a seek the sink reports no position until the new audio
            // starts; the old one would release the new hops early.
            positionUs = C.TIME_UNSET
        }
    }

    internal fun record(timeUs: Long, beat: Float, energy: Float) {
        synchronized(lock) {
            val index = (head + size) % CAPACITY
            times[index] = timeUs
            beats[index] = beat
            energies[index] = energy
            if (size < CAPACITY) {
                size++
            } else {
                head = (head + 1) % CAPACITY
            }
        }
    }

    internal fun position(us: Long) {
        synchronized(lock) {
            positionUs = us
            positionAtMs = SystemClock.uptimeMillis()
        }
    }

    internal fun setPlaying(value: Boolean) {
        synchronized(lock) {
            playing = value
            positionAtMs = SystemClock.uptimeMillis()
        }
    }

    /// Strongest beat heard since the previous call, current energy, and
    /// whether the music is playing right now with fresh analysis.
    fun sample(out: Sample) {
        synchronized(lock) {
            out.beat = 0f
            out.energy = lastEnergy
            val age = SystemClock.uptimeMillis() - positionAtMs
            // The renderer asks for the position every few ms while playing;
            // a stale position means paused, stalled or another engine.
            if (!enabled || !playing || positionUs == C.TIME_UNSET || age > 400) {
                out.live = false
                return
            }
            val audibleUs = positionUs + age * 1000
            var released = false
            while (size > 0 && times[head] <= audibleUs) {
                if (times[head] > consumedUs) {
                    out.beat = max(out.beat, beats[head])
                    lastEnergy = energies[head]
                    released = true
                }
                consumedUs = max(consumedUs, times[head])
                head = (head + 1) % CAPACITY
                size--
            }
            out.energy = lastEnergy
            out.live = released ||
                (consumedUs != Long.MIN_VALUE && audibleUs - consumedUs < 300_000)
        }
    }
}

/// Wraps ExoPlayer's real sink and copies nothing: it reads each PCM buffer
/// once (only while [RhythmTap.enabled]) and forwards every call unchanged.
class RhythmTapAudioSink(sink: AudioSink) : ForwardingAudioSink(sink) {
    private val analyzer = RhythmAnalyzer()
    private val hop = RhythmAnalyzer.Hop()
    private var encoding = C.ENCODING_INVALID
    private var channels = 0
    private var sampleRate = 0
    private var lastBufferUs = C.TIME_UNSET

    override fun configure(audioSinkConfig: AudioSink.AudioSinkConfig) {
        val format = audioSinkConfig.format
        encoding = if (format.sampleMimeType == MimeTypes.AUDIO_RAW) format.pcmEncoding else C.ENCODING_INVALID
        channels = format.channelCount
        sampleRate = format.sampleRate
        if (sampleRate > 0) analyzer.reset(sampleRate)
        super.configure(audioSinkConfig)
    }

    override fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long, encodedAccessUnitCount: Int): Boolean {
        // A buffer the sink could not take in full comes back again with the
        // same timestamp: analyse it only the first time.
        if (RhythmTap.enabled && presentationTimeUs != lastBufferUs) {
            lastBufferUs = presentationTimeUs
            analyze(buffer, presentationTimeUs)
        }
        return super.handleBuffer(buffer, presentationTimeUs, encodedAccessUnitCount)
    }

    private fun analyze(buffer: ByteBuffer, startUs: Long) {
        if (channels <= 0 || sampleRate <= 0) return
        val bytesPerSample = when (encoding) {
            C.ENCODING_PCM_16BIT -> 2
            C.ENCODING_PCM_FLOAT -> 4
            else -> return
        }
        val data = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        val frameBytes = bytesPerSample * channels
        val frames = data.remaining() / frameBytes
        var offset = data.position()
        for (frame in 0 until frames) {
            var sum = 0f
            for (channel in 0 until channels) {
                sum += if (bytesPerSample == 2) data.getShort(offset) / 32768f else data.getFloat(offset)
                offset += bytesPerSample
            }
            if (analyzer.push(sum / channels, hop)) {
                RhythmTap.record(startUs + frame * 1_000_000L / sampleRate, hop.beat, hop.energy)
            }
        }
    }

    override fun getCurrentPositionUs(sourceEnded: Boolean): Long {
        val position = super.getCurrentPositionUs(sourceEnded)
        if (position != AudioSink.CURRENT_POSITION_NOT_SET) RhythmTap.position(position)
        return position
    }

    override fun play() {
        RhythmTap.setPlaying(true)
        super.play()
    }

    override fun pause() {
        RhythmTap.setPlaying(false)
        super.pause()
    }

    override fun flush() {
        // Seek or track change: drop hops of the old position.
        lastBufferUs = C.TIME_UNSET
        if (sampleRate > 0) analyzer.reset(sampleRate)
        RhythmTap.clear()
        super.flush()
    }

    override fun reset() {
        RhythmTap.setPlaying(false)
        super.reset()
    }
}

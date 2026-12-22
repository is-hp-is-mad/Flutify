package com.flutify.music.flutify_app

import android.os.SystemClock
import androidx.media3.common.C
import androidx.media3.common.MimeTypes
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.max

/// Shared between the playback thread (writer, [RhythmTapAudioSink]) and the
/// lyrics background's render thread (reader, [sample]).
///
/// The sink sees decoded PCM before it reaches AudioTrack, i.e. ahead of what
/// is heard. Every hop is stored with its media timestamp, and [sample] only
/// releases hops up to the position the sink itself reports as audible (plus
/// [LEAD_US], see there), so the background pulses with the sound rather than
/// a buffer ahead of it.
///
/// Nothing is analysed unless a lyrics background with rhythm turned on is
/// alive ([acquire] / [release]).
object RhythmTap {
    /// About ten seconds of hops.
    private const val CAPACITY = 1024

    /// Beats are handed out this much before they are heard: a beat takes
    /// ~120 ms to reach full brightness and a frame or two to reach the
    /// screen, and without the head start all of that came after the sound.
    const val LEAD_US = 100_000L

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
        // What is buffered stays: after a pause the same sound goes on, and
        // sample() skips whatever has long been heard.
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

    @Volatile
    private var tempo = 0f

    @Volatile
    private var clarity = 0f

    internal fun tempo(beatsPerMinute: Float, clearness: Float) {
        tempo = beatsPerMinute
        clarity = clearness
    }

    /// One line for the diagnostic log.
    fun describe(): String = synchronized(lock) {
        val last = if (size > 0) times[(head + size - 1) % CAPACITY] else C.TIME_UNSET
        val ahead = if (size > 0 && positionUs != C.TIME_UNSET) (last - positionUs) / 1000 else -1L
        "bpm=%.1f clarity=%.2f ahead=%dms playing=%b".format(java.util.Locale.ROOT, tempo, clarity, ahead, playing)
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
            val audibleUs = positionUs + age * 1000 + LEAD_US
            var released = false
            while (size > 0 && times[head] <= audibleUs) {
                if (times[head] > consumedUs) {
                    // Not beats that passed while nobody was looking.
                    if (times[head] > audibleUs - 200_000) out.beat = max(out.beat, beats[head])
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

    /// Where the next buffer starts if the sound goes on without a gap.
    private var expectedUs = C.TIME_UNSET

    override fun configure(audioSinkConfig: AudioSink.AudioSinkConfig) {
        val format = audioSinkConfig.format
        encoding = if (format.sampleMimeType == MimeTypes.AUDIO_RAW) format.pcmEncoding else C.ENCODING_INVALID
        channels = format.channelCount
        sampleRate = format.sampleRate
        if (sampleRate > 0) analyzer.reset(sampleRate)
        expectedUs = C.TIME_UNSET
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
        // The analysis was off for a while (lyrics closed): the tempo tracker
        // must not join the sound before and after the gap.
        if (expectedUs != C.TIME_UNSET && abs(startUs - expectedUs) > 100_000) analyzer.reset(sampleRate)
        expectedUs = startUs + frames * 1_000_000L / sampleRate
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
        RhythmTap.tempo(analyzer.beatsPerMinute, analyzer.steadiness)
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
        expectedUs = C.TIME_UNSET
        if (sampleRate > 0) analyzer.reset(sampleRate)
        RhythmTap.clear()
        super.flush()
    }

    override fun reset() {
        RhythmTap.setPlaying(false)
        super.reset()
    }
}

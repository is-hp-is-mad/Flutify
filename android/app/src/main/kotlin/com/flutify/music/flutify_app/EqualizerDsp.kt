package com.flutify.music.flutify_app

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.sin

/// What the equalizer should do: a level for everything (preamp), then one
/// peaking filter per frequency. Gains are in dB.
class EqualizerShape(
    val frequencies: DoubleArray,
    val gains: DoubleArray,
    val q: Double,
    val preamp: Double,
) {
    /// The gain at a frequency between the bands, with the preamp, for
    /// equalizers that have other bands.
    fun at(frequency: Double): Double {
        val next = frequencies.indexOfFirst { it >= frequency }
        val gain = when (next) {
            -1 -> gains.last()
            0 -> gains.first()
            else -> {
                val share = ln(frequency / frequencies[next - 1]) / ln(frequencies[next] / frequencies[next - 1])
                gains[next - 1] + share * (gains[next] - gains[next - 1])
            }
        }
        return gain + preamp
    }

    companion object {
        /// `EqualizerCurve.toJson()`.
        fun of(curve: Map<String, Any?>): EqualizerShape {
            fun number(value: Any?) = (value as Number).toDouble()
            fun numbers(key: String) = (curve[key] as List<*>).map(::number).toDoubleArray()
            return EqualizerShape(
                numbers("frequencies"), numbers("gains"), number(curve["q"]), number(curve["preamp"]),
            )
        }
    }
}

/// Peaking filters in a row, on interleaved 16-bit samples (formulas of the
/// Audio EQ Cookbook, the same as in Web Audio).
///
/// Changes glide in small steps, so that moving a slider doesn't crackle.
class EqualizerDsp(private val sampleRate: Int, private val channels: Int) {
    private var frequencies = DoubleArray(0)
    private var q = 1.0
    private var target = DoubleArray(0)
    private var current = DoubleArray(0)
    private var targetPreamp = 0.0
    private var preamp = 0.0
    private var level = 1.0

    /// b0, b1, b2, a1, a2 of each filter, and two stored values per channel.
    private var coefficients = Array(0) { DoubleArray(5) }
    private var state = Array(0) { DoubleArray(0) }

    /// Nothing to do: the sound can pass as it is.
    val idle: Boolean
        get() = preamp == 0.0 && targetPreamp == 0.0 &&
            current.all { it == 0.0 } && target.all { it == 0.0 }

    /// Null turns it off. [glide] is for sound that is already being heard.
    fun set(shape: EqualizerShape?, glide: Boolean = true) {
        aim(shape)
        if (glide) return
        while (preamp != targetPreamp || !current.contentEquals(target)) step()
    }

    private fun aim(shape: EqualizerShape?) {
        if (shape == null) {
            target = DoubleArray(target.size)
            targetPreamp = 0.0
            return
        }
        if (!shape.frequencies.contentEquals(frequencies) || shape.q != q) {
            frequencies = shape.frequencies.copyOf()
            q = shape.q
            current = DoubleArray(frequencies.size)
            coefficients = Array(frequencies.size) { doubleArrayOf(1.0, 0.0, 0.0, 0.0, 0.0) }
            state = Array(frequencies.size) { DoubleArray(2 * channels) }
        }
        target = shape.gains.copyOf()
        targetPreamp = shape.preamp
    }

    /// Forgets the sound so far, for example after a seek.
    fun reset() {
        state.forEach { it.fill(0.0) }
    }

    /// [count] values from [read], each handed to [write].
    inline fun process(count: Int, read: () -> Short, write: (Short) -> Unit) {
        var done = 0
        while (done < count) {
            step()
            val end = minOf(count, done + STEP * channelCount)
            while (done < end) {
                for (channel in 0 until channelCount) {
                    write(filter(read(), channel))
                    done++
                }
            }
        }
    }

    @PublishedApi
    internal val channelCount get() = channels

    @PublishedApi
    internal fun filter(sample: Short, channel: Int): Short {
        var x = sample * level
        for (i in coefficients.indices) {
            val c = coefficients[i]
            val s = state[i]
            val at = 2 * channel
            val y = c[0] * x + s[at]
            s[at] = c[1] * x - c[3] * y + s[at + 1]
            s[at + 1] = c[2] * x - c[4] * y
            x = y
        }
        return Math.round(x).coerceIn(Short.MIN_VALUE.toLong(), Short.MAX_VALUE.toLong()).toShort()
    }

    /// Goes a little further towards what was asked for.
    @PublishedApi
    internal fun step() {
        if (preamp != targetPreamp) {
            preamp = glide(preamp, targetPreamp)
            level = 10.0.pow(preamp / 20)
        }
        for (i in current.indices) {
            if (current[i] == target[i]) continue
            current[i] = glide(current[i], target[i])
            val a = 10.0.pow(current[i] / 40)
            // A band above what the sound can hold does nothing
            val frequency = frequencies[i]
            if (frequency >= sampleRate * 0.49) continue
            val w = 2 * PI * frequency / sampleRate
            val alpha = sin(w) / (2 * q)
            val a0 = 1 + alpha / a
            coefficients[i] = doubleArrayOf(
                (1 + alpha * a) / a0,
                -2 * cos(w) / a0,
                (1 - alpha * a) / a0,
                -2 * cos(w) / a0,
                (1 - alpha / a) / a0,
            )
        }
    }

    private fun glide(from: Double, to: Double): Double =
        if (abs(to - from) <= MAX_STEP_DB) to else from + if (to > from) MAX_STEP_DB else -MAX_STEP_DB

    companion object {
        /// Frames between two steps.
        const val STEP = 64
        private const val MAX_STEP_DB = 0.25
    }
}

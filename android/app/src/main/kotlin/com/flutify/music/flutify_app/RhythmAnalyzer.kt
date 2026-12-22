package com.flutify.music.flutify_app

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.log2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/// Lyrics background rhythm: turns mono PCM into one (beat, energy) pair every
/// 10 ms, by onset strength in three bands plus tempo and beat tracking. A
/// line-by-line port of windows/runner/rhythm_analyzer.h (see the comments
/// there), so both platforms pulse on the same beats. Predicted beats aren't
/// announced early here: the sink sees the sound ahead of time anyway
/// ([RhythmTap.sample]).
class RhythmAnalyzer {
    class Hop {
        var beat = 0f
        var energy = 0f
        var audible = false
    }

    private var sampleRate = 44100
    private var hopLength = 441
    private var hopSeconds = 0.01f
    private var lowCoefficient = 0f
    private var highCoefficient = 0f
    private var peakDecay = 0f
    private var meanAlpha = 0f
    private var count = 0
    private var lowA = 0f
    private var lowB = 0f
    private var middle = 0f
    private val sum = FloatArray(BANDS)
    private var sumFull = 0f
    private var fullPeak = 0f
    private val bandPeak = FloatArray(BANDS)
    private val level1 = FloatArray(BANDS)
    private val level2 = FloatArray(BANDS)
    private var onsetMean = 0f
    private var onsetVariance = 0f
    private val onsets = FloatArray(HISTORY)
    private val scores = FloatArray(HISTORY)
    private val smooth = FloatArray(HISTORY)
    private val correlation = FloatArray(4 * LONGEST + 3)
    private val closeness = FloatArray(2 * LONGEST + 2)
    private var now = 0
    private var period = 0f
    private var clarity = 0f
    private var untilBeat = -1
    private var untilPrediction = -1
    private var due = false
    private var announced = false
    private var beatAhead = false
    private var loudestSinceBeat = 0f
    private var usualAccent = 0.7f
    private var sinceBeat = 0f
    private var lastStrength = 0f
    private var warmupHops = 50
    private var quietHops = 0
    private var energy = 0f

    /// The tempo found (0 = none yet) and how clearly it stands out, 0..1.
    val beatsPerMinute: Float get() = if (period > 0f) 6000f / period else 0f
    val steadiness: Float get() = clarity

    fun reset(rate: Int) {
        sampleRate = max(8000, rate)
        hopLength = sampleRate / 100
        hopSeconds = hopLength.toFloat() / sampleRate
        lowCoefficient = coefficient(150.0)
        highCoefficient = coefficient(3000.0)
        peakDecay = exp(-hopSeconds / 6f)
        meanAlpha = 1f - exp(-hopSeconds / 1.5f)
        count = 0; lowA = 0f; lowB = 0f; middle = 0f
        sumFull = 0f; fullPeak = 0f
        sum.fill(0f); bandPeak.fill(0f); level1.fill(0f); level2.fill(0f)
        onsetMean = 0f; onsetVariance = 0f
        sinceBeat = 0f; lastStrength = 0f
        forget()
        // The peaks start at zero, so the first audible hops always look like
        // a huge onset: learn the level for half a second first.
        warmupHops = 50
        quietHops = 0
        energy = 0f
    }

    /// Feeds one mono sample in [-1, 1]; returns true and fills [out] when a
    /// hop completes.
    fun push(sample: Float, out: Hop): Boolean {
        lowA += lowCoefficient * (sample - lowA)
        lowB += lowCoefficient * (lowA - lowB)
        middle += highCoefficient * (sample - middle)
        val mid = middle - lowA
        val high = sample - middle
        sum[0] += lowB * lowB
        sum[1] += mid * mid
        sum[2] += high * high
        sumFull += sample * sample
        if (++count < hopLength) return false

        val full = sqrt(sumFull / count)
        val audible = full > 0.003f
        fullPeak = max(full, fullPeak * peakDecay)
        var onset = 0f
        for (b in 0 until BANDS) {
            val rms = sqrt(sum[b] / count)
            sum[b] = 0f
            bandPeak[b] = max(rms, bandPeak[b] * peakDecay)
            val level = ln(1f + 2f * rms / max(bandPeak[b], 1e-3f))
            onset += WEIGHTS[b] * max(0f, level - level2[b])
            level2[b] = level1[b]
            level1[b] = level
        }
        count = 0; sumFull = 0f
        // The ripple of a held chord isn't a hit.
        onset = if (audible && warmupHops == 0) max(0f, onset - 0.03f) else 0f

        // How far the hop stands out of the last seconds: 1 is a clear hit, a
        // strong accent goes beyond.
        val deviation = sqrt(max(onsetVariance, 0f))
        val accent = ((onset - onsetMean) / (4 * deviation + 0.06f)).coerceIn(0f, 3f)
        val salience = min(accent, 1f)
        val delta = onset - onsetMean
        onsetMean += meanAlpha * delta
        onsetVariance += meanAlpha * (delta * delta - onsetVariance)

        now++
        onsets[now and MASK] = accent
        track(accent)

        // Gaps between hits don't stop the beat, half a second of silence
        // does: what follows is a new song, so find its tempo afresh.
        quietHops = if (audible) 0 else quietHops + 1
        val sounding = quietHops < 50
        if (quietHops == 50) forget()
        sinceBeat += hopSeconds
        var beat = 0f
        if (warmupHops > 0) {
            warmupHops--
        } else if (sounding) {
            if (period > 0f && clarity > STEADY) {
                if (due && sinceBeat >= SHORTEST_GAP) {
                    // The hit itself may still be to come: assume the usual
                    // strength.
                    var expected = max(salience, usualAccent)
                    for (i in 1..4) expected = max(expected, onsets[(now - i) and MASK])
                    beat = 0.5f + 0.5f * min(expected, 1f)
                    loudestSinceBeat = 0f
                    beatAhead = true
                }
            } else if (salience > 0.65f && sinceBeat >= SHORTEST_GAP) {
                beat = salience
                beatAhead = false
            }
            if (beatAhead) {
                loudestSinceBeat = max(loudestSinceBeat, salience)
                if (sinceBeat >= 0.05f && beat == 0f) {
                    usualAccent += 0.25f * (loudestSinceBeat - usualAccent)
                    beatAhead = false
                }
                // A harder hit than expected: top the beat up.
                val strength = 0.5f + 0.5f * salience
                if (beat == 0f && strength > lastStrength + 0.05f) beat = strength
            }
            if (beat > 0f) {
                if (sinceBeat >= SHORTEST_GAP) sinceBeat = 0f
                lastStrength = beat
            }
        }

        val f = full / max(fullPeak, 1e-3f)
        val target = if (audible) f else 0f
        energy += (target - energy) * if (target > energy) 0.3f else 0.04f

        out.beat = beat
        out.energy = energy.coerceIn(0f, 1f)
        out.audible = audible
        return true
    }

    /// Drops the tempo and the onsets it came from.
    private fun forget() {
        onsets.fill(0f); scores.fill(0f)
        now = 0
        period = 0f; clarity = 0f
        untilBeat = -1; untilPrediction = -1
        due = false; announced = false
        usualAccent = 0.7f
        beatAhead = false
    }

    private fun coefficient(hertz: Double): Float =
        (1.0 - exp(-2.0 * Math.PI * hertz / sampleRate)).toFloat()

    /// The best score about one beat before hop [at], weighted by how close to
    /// exactly one beat it is.
    private fun bestBefore(at: Int): Float {
        var best = 0f
        for (lag in max(1, (period * 0.5f).toInt())..(period * 2f).toInt()) {
            best = max(best, closeness[lag] * scores[(at - lag) and MASK])
        }
        return best
    }

    private fun track(accent: Float) {
        due = false
        if (now % 50 == 0) updateTempo()
        if (period <= 0f) {
            scores[now and MASK] = accent
            return
        }
        scores[now and MASK] = 0.1f * accent + 0.9f * bestBefore(now)
        if (untilBeat > 0) {
            untilBeat--
            if (!announced && untilBeat <= 0) {
                due = true
                announced = true
            }
            if (untilBeat == 0) untilPrediction = (period / 2 + 0.5f).toInt()
        }
        if (untilBeat <= 0 && --untilPrediction <= 0) predict()
    }

    /// Runs the score one beat ahead without new onsets and picks its peak;
    /// half a beat from now, where the present beat goes on, wins unless
    /// another place is clearly better.
    private fun predict() {
        val span = (period + 0.5f).toInt()
        var best = -1f
        var bestAt = span / 2
        for (i in 1..span) {
            val score = 0.9f * bestBefore(now + i)
            scores[(now + i) and MASK] = score
            val off = (i - period / 2) / (period / 8)
            val weighted = score * (1f + STAY * exp(-0.5f * off * off))
            if (weighted > best) {
                best = weighted
                bestAt = i
            }
        }
        untilBeat = max(1, bestAt)
        announced = false
    }

    private fun correlate(lag: Int): Float {
        var total = 0f
        val terms = HISTORY - lag
        for (i in 0 until terms) total += smooth[i] * smooth[i + lag]
        return total / terms
    }

    /// The highest correlation within [reach] hops of [lag].
    private fun near(lag: Int, reach: Int): Float {
        var best = correlation[lag]
        for (i in 1..reach) best = max(best, max(correlation[lag - i], correlation[lag + i]))
        return best
    }

    private fun updateTempo() {
        if (now < 200) return
        var mean = 0f
        for (i in 0 until HISTORY) {
            val at = now + 1 + i
            val next = if (i + 1 < HISTORY) onsets[(at + 1) and MASK] else 0f
            smooth[i] = 0.25f * onsets[(at - 1) and MASK] + 0.5f * onsets[at and MASK] + 0.25f * next
            mean += smooth[i] / HISTORY
        }
        for (i in 0 until HISTORY) smooth[i] -= mean
        val power = correlate(0)
        if (power < 1e-5f) {
            clarity *= 0.7f
            return
        }
        for (lag in SHORTEST - 1..4 * LONGEST + 2) correlation[lag] = correlate(lag) / power
        var best = 0f
        var bestLag = 0
        var bestRepeats = 0f
        for (lag in SHORTEST..LONGEST) {
            // A real beat also repeats after two and four beats; a syncopated
            // figure (three eighths, say) doesn't.
            val repeats = (correlation[lag] + near(2 * lag, 1) + near(4 * lag, 2)) / 3
            // Tempos near 120 BPM are the likely ones; the present tempo keeps
            // a head start so it doesn't flip between half and double.
            val octaves = log2(lag / 50f)
            var score = repeats * exp(-0.5f * octaves * octaves / (0.7f * 0.7f))
            if (period > 0f && abs(lag - period) < 0.06f * period) score *= 1.4f
            if (score > best) {
                best = score
                bestLag = lag
                bestRepeats = repeats
            }
        }
        if (bestLag == 0) {
            clarity *= 0.7f
            return
        }
        val before = correlation[bestLag - 1]
        val after = correlation[bestLag + 1]
        val bend = before - 2 * correlation[bestLag] + after
        val shift = if (bend < -1e-6f) (0.5f * (before - after) / bend).coerceIn(-0.5f, 0.5f) else 0f
        period = bestLag + shift
        clarity += 0.5f * (bestRepeats - clarity)
        for (lag in 1..2 * LONGEST + 1) {
            val off = TIGHTNESS * ln(lag / period)
            closeness[lag] = exp(-0.5f * off * off)
        }
        // Follow the last 5 s again at this tempo, so that the phase doesn't
        // stay stuck on an old one.
        for (back in 499 downTo 0) {
            val hop = now - back
            val accent = onsets[hop and MASK]
            scores[hop and MASK] = if (back > 499 - LONGEST) accent else 0.1f * accent + 0.9f * bestBefore(hop)
        }
    }

    private companion object {
        const val BANDS = 3
        val WEIGHTS = floatArrayOf(0.5f, 0.35f, 0.15f)
        const val HISTORY = 1024
        const val MASK = HISTORY - 1

        // Beat periods considered, in hops of 10 ms: 176 to 60 BPM.
        const val SHORTEST = 34
        const val LONGEST = 100
        const val STEADY = 0.2f
        const val SHORTEST_GAP = 0.325f
        const val STAY = 0.3f
        const val TIGHTNESS = 8f
    }
}

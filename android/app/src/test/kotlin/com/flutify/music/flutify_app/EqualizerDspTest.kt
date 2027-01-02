package com.flutify.music.flutify_app

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class EqualizerDspTest {
    private val bands = doubleArrayOf(31.0, 62.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0)

    private fun shape(preamp: Double = 0.0, vararg gains: Pair<Int, Double>) =
        EqualizerShape(bands, DoubleArray(10).also { for ((i, g) in gains) it[i] = g }, 1.41, preamp)

    /// A second of a tone on the left, silence on the right.
    private fun tone(frequency: Double, rate: Int = 44100, height: Double = 4000.0) =
        ShortArray(rate * 2) { if (it % 2 == 0) (height * sin(2 * PI * frequency * (it / 2) / rate)).toInt().toShort() else 0 }

    private fun run(dsp: EqualizerDsp, input: ShortArray): ShortArray {
        val output = ShortArray(input.size)
        var read = 0
        var written = 0
        dsp.process(input.size, { input[read++] }, { output[written++] = it })
        assertEquals(input.size, written)
        return output
    }

    /// Level of the second half of one channel, in dB.
    private fun level(samples: ShortArray, channel: Int = 0): Double {
        val values = (samples.size / 4 until samples.size / 2).map { samples[it * 2 + channel].toDouble() }
        return 20 * log10(sqrt(values.sumOf { it * it } / values.size) + 1e-9)
    }

    private fun change(frequency: Double, shape: EqualizerShape, rate: Int = 44100): Double {
        val dsp = EqualizerDsp(rate, 2).also { it.set(shape, glide = false) }
        val input = tone(frequency, rate)
        val output = run(dsp, input)
        assertTrue("the silent channel stays silent", (1 until output.size step 2).all { output[it].toInt() == 0 })
        return level(output) - level(input)
    }

    @Test
    fun `a band changes its own frequency by its gain and leaves far ones alone`() {
        assertEquals(6.0, change(1000.0, shape(0.0, 5 to 6.0)), 0.1)
        assertEquals(-12.0, change(62.0, shape(0.0, 1 to -12.0), 48000), 0.2)
        assertEquals(0.0, change(8000.0, shape(0.0, 5 to 6.0)), 0.1)
        assertEquals(-5.0, change(1000.0, shape(-5.0)), 0.1)
    }

    @Test
    fun `a band above the sample rate is left out`() {
        assertEquals(0.0, change(1000.0, shape(0.0, 9 to 12.0), 22050), 0.1)
    }

    @Test
    fun `off changes nothing, and turning it off gets there`() {
        val dsp = EqualizerDsp(44100, 2)
        assertTrue(dsp.idle)
        dsp.set(shape(-6.0, 5 to 6.0))
        assertFalse(dsp.idle)
        run(dsp, tone(1000.0))
        dsp.set(null)
        assertFalse("glides back first", dsp.idle)
        run(dsp, tone(1000.0))
        assertTrue(dsp.idle)
    }

    @Test
    fun `a change while playing does not crackle`() {
        val dsp = EqualizerDsp(44100, 2)
        val input = tone(440.0)
        dsp.set(shape(-12.0, 4 to 12.0))
        val output = run(dsp, input)
        val jump = (2 until output.size step 2).maxOf { abs(output[it] - output[it - 2]) }
        // The tone itself moves by 250 from one sample to the next
        assertTrue("jump $jump", jump < 300)
    }

    @Test
    fun `loud sound is cut off instead of wrapping around`() {
        val dsp = EqualizerDsp(44100, 2).also { it.set(shape(0.0, 5 to 12.0), glide = false) }
        val output = run(dsp, tone(1000.0, height = 30000.0))
        assertEquals(Short.MAX_VALUE, output.max())
        assertEquals(Short.MIN_VALUE, output.min())
        assertTrue((4000 until output.size step 2).all { abs(output[it] - output[it - 2]) < 20000 })
    }

    @Test
    fun `between the bands the gain is in between`() {
        val shape = shape(-3.0, 4 to 6.0)
        assertEquals(3.0, shape.at(500.0), 1e-9)
        assertEquals(0.0, shape.at(sqrt(500.0 * 1000.0)), 1e-9)
        assertEquals(-3.0, shape.at(20.0), 1e-9)
        assertEquals(-3.0, shape.at(20000.0), 1e-9)
    }

    @Test
    fun `no bands, no change`() {
        val dsp = EqualizerDsp(44100, 1)
        val input = ShortArray(1000) { (it * 7).toShort() }
        assertArrayEquals(input, run(dsp, input))
    }
}

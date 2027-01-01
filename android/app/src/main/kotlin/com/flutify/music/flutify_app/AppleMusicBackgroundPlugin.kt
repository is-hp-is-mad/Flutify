@file:Suppress("DEPRECATION")

package com.flutify.music.flutify_app

import android.content.Context
import android.graphics.*
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.renderscript.Allocation
import android.renderscript.Element
import android.renderscript.RenderScript
import android.renderscript.ScriptIntrinsicBlur
import android.view.Surface
import android.view.animation.PathInterpolator
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import kotlin.math.*

/** Independent port of the documented micro-bitmap pipeline, not Apple code. */
class AppleMusicBackgroundPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var binding: FlutterPlugin.FlutterPluginBinding
    private lateinit var channel: MethodChannel
    private lateinit var thread: HandlerThread
    private lateinit var worker: Handler
    private val main = Handler(Looper.getMainLooper())
    private val backgrounds = mutableMapOf<Long, MicroArtwork>()
    private var attached = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        this.binding = binding
        attached = true
        thread = HandlerThread("lyrics-micro-canvas").apply { start() }
        worker = Handler(thread.looper)
        channel = MethodChannel(binding.binaryMessenger, "com.flutify/apple_music_background")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "create") {
            val entry = binding.textureRegistry.createSurfaceTexture()
            val background = MicroArtwork(binding.applicationContext, entry, worker)
            backgrounds[entry.id()] = background
            result.success(entry.id())
            return
        }
        val id = call.argument<Number>("id")?.toLong()
        val background = backgrounds[id]
        if (call.method == "dispose") {
            backgrounds.remove(id)
            if (background != null) worker.post { background.close(); main.post { release(background) } }
            result.success(null)
            return
        }
        if (background == null) {
            result.error("missing_texture", "Background is no longer available", null)
            return
        }
        if (call.method == "rhythm") {
            val beat = call.argument<Number>("beat")?.toFloat() ?: 0f
            val level = call.argument<Number>("energy")?.toFloat() ?: 0f
            worker.post { background.push(beat, level) }
            result.success(null)
            return
        }
        if (call.method == "rhythmLive") {
            result.success(background.rhythmState())
            return
        }
        if (call.method == "rhythmReport") {
            // For the diagnostic log: what the beat tracker makes of the track.
            result.success(RhythmTap.describe())
            return
        }
        if (call.method != "configure" && call.method != "artwork") {
            result.notImplemented()
            return
        }
        worker.post {
            try {
                if (call.method == "configure") background.configure(call)
                else {
                    background.setArtwork(call.argument<ByteArray>("bytes"))
                    background.setLights(
                        call.argument<List<Number>>("lights"),
                        call.argument<Number>("lightStrength")?.toFloat() ?: .8f,
                    )
                }
                main.post { result.success(null) }
            } catch (e: Exception) {
                main.post { result.error("background_render", "Unable to update background", null) }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attached = false
        channel.setMethodCallHandler(null)
        val remaining = backgrounds.values.toList()
        backgrounds.clear()
        worker.post {
            remaining.forEach { it.close(); main.post { release(it) } }
            thread.quitSafely()
        }
    }

    /** The engine drops its textures when it goes, and can't be asked to after that. */
    private fun release(background: MicroArtwork) {
        if (attached) background.entry.release()
        else background.entry.surfaceTexture().release()
    }
}

private class MicroArtwork(
    private val context: Context,
    val entry: TextureRegistry.SurfaceTextureEntry,
    private val handler: Handler,
) {
    private val surface = Surface(entry.surfaceTexture())
    private var active = false
    private var reduced = false
    private var slow = false
    private var dark = true
    private var width = 1
    private var height = 1
    private var divisor = 24
    private var disposed = false
    private var staticMode = false
    private var overruns = 0
    private var elapsed = 0.0
    private var clock = 0L
    private var lastTick = 0L
    private var fadeStart = 0L
    private var artwork: Bitmap? = null
    private var queued: Bitmap? = null
    private var previous: Bitmap? = null
    private var buffer: Bitmap? = null
    private var blurred: Bitmap? = null
    private var distorted: Bitmap? = null
    private var dirty = true
    private var rs: RenderScript? = null
    private var blur: ScriptIntrinsicBlur? = null
    private var input: Allocation? = null
    private var output: Allocation? = null
    private val fadeCurve = PathInterpolator(0f, 0f, .3f, 1f)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private var meshVariant = 0
    private val tick = Runnable { render() }

    // Rhythm: while the lyrics view is open with "follow the beat" on, a soft
    // glow in one of the cover's colors moves on to the next of three places
    // with each beat of the playing track, and the covers swell and swirl
    // ahead a little; loud passages flow faster. Paused or without analysis it eases back to the plain flow
    // above. Beats come from ExoPlayer's decoded audio (RhythmTap) or,
    // when that is silent (local files), from Spotify's beat analysis that
    // Dart pushes in ("rhythm" calls). Same numbers as RhythmFollower (audio_rhythm.dart).
    private var holdsTap = false
    private val rhythm = RhythmTap.Sample()
    private val lights = Array(3) { Glow() }
    private var light = 2
    private var sinceBeat = 1e6f
    private var resting = true
    /// Usual time between beats, in milliseconds.
    private var period = 600f
    /// The push a beat gives the covers.
    private var pulse = 0f
    private val lightColors = intArrayOf(0x907B5C, 0x65819D, 0x907687)
    private val shownColors = Array(3) { floatArrayOf(.49f, .49f, .49f) }
    private var lightStrength = .8f
    private var shownStrength = .8f
    private var energy = 0f
    private var liveMix = 0f
    private var pushedBeat = 0f
    private var pushedEnergy = 0f
    private var pushedAt = 0L
    /// Whether the decoded audio drove the last frame; Dart asks so it only
    /// fetches Spotify's beat analysis when needed.
    @Volatile
    private var tapLive = false

    fun configure(call: MethodCall) {
        val nextActive = call.argument<Boolean>("active") ?: false
        if (nextActive != active) lastTick = 0
        active = nextActive
        if (!active) {
            // With no ticking clock, a pending fade would retain the old cover
            // forever. Settle on the latest artwork before rendering one frame.
            previous?.recycle(); previous = null
            queued?.let { queued = null; beginArtwork(it) }
            // Motion switched off (battery saver, reduced motion): don't stay
            // lit from the last beat. Merely covered by a sheet, the frozen
            // frame stays as it is: a sudden change behind it reads as a flash.
            if (call.argument<Boolean>("still") == true) settleRhythm()
        }
        val nextReduced = call.argument<Boolean>("reducedEffects") ?: false
        val nextDark = call.argument<Boolean>("dark") ?: true
        val density = call.argument<Number>("density")?.toDouble() ?: 1.0
        val nextDivisor = if (nextReduced) 72 else if (density * 160 >= 420) 24 else 16
        val nextWidth = (call.argument<Number>("width")?.toInt() ?: 1).coerceIn(1, 8192)
        val nextHeight = (call.argument<Number>("height")?.toInt() ?: 1).coerceIn(1, 8192)
        if (nextWidth != width || nextHeight != height || nextDivisor != divisor || nextDark != dark) dirty = true
        width = nextWidth; height = nextHeight; divisor = nextDivisor
        reduced = nextReduced; dark = nextDark
        slow = call.argument<Boolean>("reduceMotion") ?: false
        // Devices already judged too slow (static mode) don't follow the beat:
        // a rhythm frame every 33 ms is the very cost static mode avoids.
        setTap((call.argument<Boolean>("rhythm") ?: false) && !staticMode)
        entry.surfaceTexture().setDefaultBufferSize(max(1, width / divisor), max(1, height / divisor))
        schedule()
    }

    fun setArtwork(bytes: ByteArray?) {
        // Flutter sends a decoded 128px PNG. Bound both encoded and decoded data.
        require(bytes == null || bytes.size <= 1024 * 1024)
        val image = if (bytes == null) Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.BLACK) }
        else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            require(bounds.outWidth in 1..512 && bounds.outHeight in 1..512)
            requireNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size))
        }
        if (previous != null) {
            queued?.recycle()
            queued = image
        } else beginArtwork(image)
        schedule()
    }

    /// Colors (RGB) and strength of the lights for the current cover, picked in
    /// Dart (RhythmPalette).
    fun setLights(colors: List<Number>?, strength: Float) {
        colors?.forEachIndexed { i, color -> if (i < lightColors.size) lightColors[i] = color.toInt() }
        lightStrength = strength.coerceIn(0f, 1f)
        // Nothing fades while the background stands still: a new cover then
        // starts plain instead of under the light of the previous one.
        if (!active) settleRhythm()
    }

    /// Back to the plain look at once, with the current cover's colors ready
    /// for the next beat.
    private fun settleRhythm() {
        if (liveMix > 0f) dirty = true
        lights.forEach { it.reset() }
        light = lights.size - 1; sinceBeat = 1e6f
        resting = true; period = 600f; pulse = 0f
        energy = 0f; liveMix = 0f
        shownStrength = lightStrength
        for (i in lights.indices) for (channel in 0..2) shownColors[i][channel] = lightChannel(i, channel)
    }

    private fun lightChannel(i: Int, channel: Int): Float = (lightColors[i] shr (16 - 8 * channel) and 0xFF) / 255f

    private fun beginArtwork(image: Bitmap) {
        previous = if (active) blurred?.copy(Bitmap.Config.ARGB_8888, false) else null
        artwork?.recycle()
        artwork = image
        fadeStart = clock
        meshVariant = (meshVariant + 1) % 5
        dirty = true
    }

    private fun schedule() {
        handler.removeCallbacks(tick)
        if (!disposed) handler.post(tick)
    }

    private fun ensureBuffers(w: Int, h: Int) {
        if (buffer?.width == w && buffer?.height == h) return
        input?.destroy(); output?.destroy()
        buffer?.recycle(); blurred?.recycle(); distorted?.recycle()
        buffer = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        blurred = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        distorted = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val runtime = rs ?: RenderScript.create(context).also { rs = it }
        if (blur == null) blur = ScriptIntrinsicBlur.create(runtime, Element.U8_4(runtime)).apply { setRadius(25f) }
        input = Allocation.createFromBitmap(runtime, buffer)
        output = Allocation.createTyped(runtime, input!!.type)
    }

    private fun compose() {
        val image = artwork ?: return
        val w = max(1, (width * 1.3 / divisor).roundToInt())
        val h = max(1, (height * 1.3 / divisor).roundToInt())
        ensureBuffers(w, h)
        val canvas = Canvas(buffer!!)
        canvas.drawColor(Color.BLACK)
        val side = (max(w, h) * 1.3f).roundToInt().toFloat()
        paint.shader = null; paint.alpha = 255
        paint.colorFilter = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(if (reduced) 3.5f else 2.5f) })
        val periods = doubleArrayOf(-120000.0, 90000.0, 70000.0)
        for (i in 0..2) {
            val angle = ((elapsed / periods[i]) % 1 * 360).toFloat()
            val matrix = Matrix().apply {
                setScale(side / image.width, side / image.height)
                postRotate(angle, side / 2, side / 2)
                if (i > 0) postScale(1f + swell(), 1f + swell(), side / 2, side / 2)
                postTranslate((w - side) / 2, (h - side) / 2)
                if (i == 1) postTranslate(-.95f * w, -.7f * h)
                if (i == 2) { postTranslate(-.5f * w, .7f * h); postRotate(angle, w / 2f, h / 2f) }
            }
            canvas.drawBitmap(image, matrix, paint)
        }
        paint.colorFilter = null
        var source = buffer!!
        if (staticMode) {
            val mesh = FloatArray(72)
            for (y in 0..5) for (x in 0..5) {
                val i = (y * 6 + x) * 2
                val edge = sin(PI * x / 5) * sin(PI * y / 5)
                mesh[i] = (w * (x / 5.0 + .16 * edge * sin(y + meshVariant.toDouble()))).toFloat()
                mesh[i + 1] = (h * (y / 5.0 + .16 * edge * cos(x + meshVariant.toDouble()))).toFloat()
            }
            Canvas(distorted!!).apply { drawColor(Color.BLACK); drawBitmapMesh(source, 5, 5, mesh, 0, null, 0, paint) }
            source = distorted!!
        }
        Canvas(source).apply {
            drawColor((if (dark) 0x80 else 0x4D) shl 24)
            drawColor(if (dark) 0x0DFFFFFF else 0x1AFFFFFF)
        }
        input!!.copyFrom(source)
        blur!!.setInput(input)
        blur!!.forEach(output)
        output!!.copyTo(blurred)
        dirty = false
    }

    private fun draw(canvas: Canvas, image: Bitmap, alpha: Int) {
        val shader = BitmapShader(image, Shader.TileMode.MIRROR, Shader.TileMode.MIRROR)
        val span = 1.3f
        shader.setLocalMatrix(Matrix().apply {
            setScale(canvas.width * span / image.width, canvas.height * span / image.height)
            postTranslate(-canvas.width * (span - 1) / 2, -canvas.height * (span - 1) / 2)
        })
        paint.shader = shader; paint.alpha = alpha; paint.colorFilter = null
        canvas.drawRect(0f, 0f, canvas.width.toFloat(), canvas.height.toFloat(), paint)
        paint.shader = null; paint.alpha = 255
    }

    /// The lights over the finished background: each one blends what is under
    /// it towards its color. Same places, sizes and strengths as
    /// LiquidArtworkPainter._paintLight.
    private fun drawLights(canvas: Canvas, shown: Float) {
        val w = canvas.width.toFloat()
        val h = canvas.height.toFloat()
        val scale = sqrt(w * h)
        val seconds = elapsed / 1000
        for (i in lights.indices) {
            val level = liveMix * lights[i].value
            val amount = level * shownStrength * shown
            if (amount < .004f) continue
            val x = w * (LIGHT_X[i] + .10f * sin(seconds * .21 + i * 2).toFloat())
            val y = h * (LIGHT_Y[i] + .07f * cos(seconds * .17 + i * 1.7).toFloat())
            val reach = scale * (.62f + .10f * level)
            drawLight(canvas, x, y, reach, shownColors[i], amount)
        }
    }

    private fun drawLight(canvas: Canvas, x: Float, y: Float, reach: Float, color: FloatArray, alpha: Float) {
        val rgb = Color.rgb((color[0] * 255).roundToInt(), (color[1] * 255).roundToInt(), (color[2] * 255).roundToInt()) and 0xFFFFFF
        val stops = IntArray(LIGHT_STOPS.size) { i ->
            // A smooth step from the middle to the edge.
            val near = 1f - LIGHT_STOPS[i]
            ((alpha * near * near * (3 - 2 * near) * 255).roundToInt() shl 24) or rgb
        }
        paint.shader = RadialGradient(x, y, reach, stops, LIGHT_STOPS, Shader.TileMode.CLAMP)
        paint.isDither = true
        canvas.drawRect(0f, 0f, canvas.width.toFloat(), canvas.height.toFloat(), paint)
        paint.isDither = false
        paint.shader = null
    }

    private fun render() {
        if (disposed) return
        val now = SystemClock.uptimeMillis()
        val dt = if (active && lastTick > 0) now - lastTick else 0L
        lastTick = if (active) now else 0
        clock += dt
        elapsed += dt * followRhythm(dt) / if (slow) 2.1 else 1.0
        try {
            if (dirty || (active && !staticMode)) {
                val start = SystemClock.elapsedRealtimeNanos()
                compose()
                if (active && !staticMode && artwork != null) {
                    // A few slow frames in a row also happen while the player
                    // opens; only a device that stays slow gives up.
                    overruns = if (SystemClock.elapsedRealtimeNanos() - start > 15_000_000) overruns + 1 else 0
                    if (overruns >= 12) {
                        // The next frame is the last one composed, so the beat
                        // ends here: later fade frames wouldn't reach it.
                        staticMode = true
                        setTap(false)
                        settleRhythm()
                        dirty = true
                    }
                }
            }
            val canvas = surface.lockCanvas(null)
            try {
                canvas.drawColor(Color.BLACK)
                previous?.let { draw(canvas, it, 255) }
                val alpha = if (previous == null) 255 else (255 * fadeCurve.getInterpolation(((clock - fadeStart) / 1000f).coerceIn(0f, 1f))).roundToInt()
                blurred?.let {
                    draw(canvas, it, alpha)
                    if (liveMix > .004f && artwork != null) drawLights(canvas, if (previous == null) alpha / 255f else 1f)
                }
            } finally { surface.unlockCanvasAndPost(canvas) }
            if (previous != null && clock - fadeStart >= 1000) {
                previous?.recycle(); previous = null
                queued?.let { queued = null; beginArtwork(it) }
            }
        } catch (e: Exception) {
            // Surface loss or unavailable intrinsic: freeze instead of spinning.
            active = false
            setTap(false)
        }
        val easing = holdsTap || liveMix > .004f
        if (active && (dirty || !staticMode || previous != null || easing)) {
            // On the beat 30 frames a second, counted from the start of this
            // one: a light opens in six of them.
            val wait = if (easing) max(1L, 33 - (SystemClock.uptimeMillis() - now)) else 42L
            handler.postDelayed(tick, wait)
        }
    }

    private fun setTap(wanted: Boolean) {
        if (wanted == holdsTap) return
        holdsTap = wanted
        if (wanted) RhythmTap.acquire() else RhythmTap.release()
    }

    /// For Dart's pump: 1 = the decoded audio drives the beat, 0 = it doesn't
    /// (push analysis readings), -1 = this device doesn't follow the beat.
    fun rhythmState(): Int = when {
        staticMode -> -1
        tapLive -> 1
        else -> 0
    }

    /// A reading from Dart's beat analysis (used while RhythmTap is silent).
    fun push(beat: Float, energy: Float) {
        if (!holdsTap) return
        pushedBeat = max(pushedBeat, beat)
        pushedEnergy = energy
        pushedAt = SystemClock.uptimeMillis()
    }

    private fun swell(): Float = liveMix * .04f * pulse

    /// Advances the beat and the lights and returns the flow speed for this
    /// frame (1 = the plain random flow).
    ///
    /// Nothing goes on and off, which read as flicker on the device: the next
    /// place opens while the last one closes, so the picture as a whole keeps
    /// its brightness. See RhythmFollower (audio_rhythm.dart) for the design.
    private fun followRhythm(dt: Long): Double {
        var live = false
        var beat = 0f
        var level = 0f
        if (holdsTap) {
            RhythmTap.sample(rhythm)
            live = rhythm.live
            beat = rhythm.beat
            level = rhythm.energy
        } else if (liveMix <= .004f) {
            // Fully eased out: back to the plain flow.
            settleRhythm()
            tapLive = false
            return 1.0
        }
        // Turned off (paused, covered): ease out instead of snapping back,
        // which read as a flash.
        tapLive = live
        if (!live && SystemClock.uptimeMillis() - pushedAt < 250) {
            live = true
            beat = pushedBeat
            level = pushedEnergy
        }
        pushedBeat = 0f
        val step = dt.toFloat()
        sinceBeat += step
        energy += ((if (live) level else 0f) - energy) * min(1f, step / 600f)
        if (live && beat > 0f) {
            hit(beat)
        } else if (!resting && sinceBeat > 2 * period) {
            resting = true
            lights[light].glide(.4f * lights[light].target, 1200f)
        }
        lights.forEach { it.advance(step) }
        pulse += (lights[light].value * exp(-sinceBeat / (.5f * period)) - pulse) * min(1f, step / 70f)
        val ease = min(1f, step / 550f)
        shownStrength += (lightStrength - shownStrength) * ease
        for (i in lights.indices) for (channel in 0..2) {
            shownColors[i][channel] += (lightChannel(i, channel) - shownColors[i][channel]) * ease
        }
        liveMix += ((if (live) 1f else 0f) - liveMix) * min(1f, step / 450f)
        return 1.0 + liveMix * (-.4 + 1.2 * energy + 2.0 * pulse)
    }

    private fun hit(beat: Float) {
        // Closer together than this is one beat, made stronger.
        val next = sinceBeat > 200f
        if (next) {
            // A longer gap is a break in the music, not its tempo.
            if (sinceBeat < 1500f) period += (sinceBeat - period) * .35f
            sinceBeat = 0f
            light = (light + 1) % lights.size
            resting = false
        }
        val amount = (.22f + .88f * beat) * (.55f + .45f * energy) * (.78f + .22f * smooth((period - 300f) / 300f))
        if (next || amount > lights[light].target) {
            lights[light].glide(min(1f, amount), max(80f, min(200f, .42f * period) - sinceBeat))
        }
        if (!next) return
        for (i in lights.indices) if (i != light) lights[i].glide(.12f * amount, .7f * period)
    }

    fun close() {
        disposed = true
        if (holdsTap) { holdsTap = false; RhythmTap.release() }
        handler.removeCallbacks(tick)
        surface.release()
        input?.destroy(); output?.destroy(); blur?.destroy(); rs?.destroy()
        listOf(artwork, queued, previous, buffer, blurred, distorted).forEach { it?.recycle() }
    }

    /// One light: glides from where it is to [target], slow at both ends.
    private class Glow {
        var value = 0f
            private set
        var target = 0f
            private set
        private var from = 0f
        private var time = 0f
        private var duration = 1f

        fun glide(to: Float, over: Float) {
            from = value
            target = to
            time = 0f
            duration = over
        }

        fun advance(step: Float) {
            time += step
            value = from + (target - from) * smooth(time / duration)
        }

        fun reset() {
            value = 0f
            target = 0f
            from = 0f
        }
    }

    private companion object {
        fun smooth(x: Float): Float {
            val t = x.coerceIn(0f, 1f)
            return t * t * (3 - 2 * t)
        }

        val LIGHT_X = floatArrayOf(.24f, .80f, .28f)
        val LIGHT_Y = floatArrayOf(.22f, .48f, .80f)
        val LIGHT_STOPS = floatArrayOf(0f, .2f, .4f, .6f, .8f, 1f)
    }
}

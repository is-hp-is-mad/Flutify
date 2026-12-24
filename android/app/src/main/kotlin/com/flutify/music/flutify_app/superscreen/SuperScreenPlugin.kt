package com.flutify.music.flutify_app.superscreen

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Display
import android.view.WindowManager
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import com.flutify.music.flutify_app.MainActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Super lyrics on other displays (channel `flutify/super_screen`): lists the
 * displays and shows a [SuperScreenMirror] on each one the user turned on.
 *
 * An external display gets a Presentation, the rear display of a Xiaomi phone
 * an activity (see [RearScreenActivity]). Messages from the app are passed on
 * to the engine behind the display without looking into them.
 *
 * Keeping the rear display (re-check every few seconds, with a pause between
 * two launches) follows hyperos-neon-pick-tuner (MIT, Copyright (c) 2026
 * AndreySkyFoxSidorov; see THIRD_PARTY_NOTICES.md).
 */
object SuperScreenPlugin {
    private const val REAR_CHECK_MS = 3000L
    private const val REAR_LAUNCH_PAUSE_MS = 5000L
    private const val REAR_OPEN_TIMEOUT_MS = 3000L
    private const val REAR_CLOSE_TIMEOUT_MS = 12000L

    private val handler = Handler(Looper.getMainLooper())
    private val mirrors = HashMap<String, SuperScreenMirror>()
    private val presentations = HashMap<String, SuperScreenPresentation>()
    private var channel: MethodChannel? = null
    private var activity = WeakReference<MainActivity>(null)
    private var displayListener: DisplayManager.DisplayListener? = null

    /** The user wants the lyrics on the rear display. */
    private var rearWanted = false

    /** The activity there is finishing because the app closed it. */
    private var rearClosing = false
    private var lastRearLaunch = 0L

    fun register(engine: FlutterEngine, activity: MainActivity) {
        this.activity = WeakReference(activity)
        val context = activity.applicationContext
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/super_screen")
        this.channel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "displays" -> {
                    result.success(displays(context))
                    announce()
                }
                "open" -> open(context, call.arguments as? String ?: "", result)
                "close" -> {
                    close(call.arguments as? String ?: "")
                    result.success(null)
                }
                "send" -> {
                    mirrors[call.argument<String>("id")]?.send(call.argument<Any>("message"))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // A mirror that outlived an earlier engine has to be found again.
        for (mirror in mirrors.values) mirror.announced = false
        engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() = Unit

            // Nobody is left to send lyrics or to answer commands.
            override fun onEngineWillDestroy() {
                if (this@SuperScreenPlugin.channel !== channel) return
                this@SuperScreenPlugin.channel = null
                for (key in mirrors.keys.toList()) close(key)
            }
        })
        listenForDisplays(context)
        // A Presentation belongs to the activity that showed it.
        activity.lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onDestroy(owner: LifecycleOwner) {
                for (key in presentations.keys.toList()) lost(key)
            }
        })
    }

    private fun listenForDisplays(context: Context) {
        if (displayListener != null) return
        val listener = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(displayId: Int) = changed()
            override fun onDisplayRemoved(displayId: Int) = changed()
            override fun onDisplayChanged(displayId: Int) = Unit

            private fun changed() {
                val present = RearDisplays.find(context).map { it.key }.toSet()
                for (key in presentations.keys.toList()) if (key !in present) lost(key)
                channel?.invokeMethod("displaysChanged", null)
            }
        }
        RearDisplays.manager(context).registerDisplayListener(listener, handler)
        displayListener = listener
    }

    private fun displays(context: Context): List<Map<String, Any>> {
        val metrics = context.resources.displayMetrics
        val main = mapOf(
            "id" to "main",
            "name" to "",
            "width" to metrics.widthPixels,
            "height" to metrics.heightPixels,
            "current" to true,
        )
        return listOf(main) + RearDisplays.find(context).map {
            mapOf(
                "id" to it.key,
                "name" to it.name,
                "width" to it.size.widthPixels,
                "height" to it.size.heightPixels,
                "rear" to it.rear,
            )
        }
    }

    // ---- Opening and closing ----

    private fun open(context: Context, key: String, result: MethodChannel.Result) {
        val target = RearDisplays.find(context).firstOrNull { it.key == key }
        if (target == null) {
            result.success(false)
        } else if (target.rear) {
            openRear(context, target.display, result)
        } else {
            result.success(present(target))
        }
    }

    private fun present(target: OtherDisplay): Boolean {
        val host = activity.get() ?: return false
        presentations[target.key]?.let { return true }
        return try {
            val presentation =
                SuperScreenPresentation(host, target.display, mirror(host, target.key))
            presentation.show()
            // Unplugged, or dismissed by the system.
            presentation.setOnDismissListener { lost(target.key) }
            presentations[target.key] = presentation
            true
        } catch (e: WindowManager.InvalidDisplayException) {
            Log.w("SuperScreen", "display ${target.key} refused", e)
            release(target.key)
            false
        }
    }

    /**
     * HyperOS can refuse without an error, so wait until it really shows. One
     * that is still closing goes first.
     */
    private fun openRear(context: Context, display: Display, result: MethodChannel.Result) {
        rearWanted = true
        var launched = false
        var deadline = now() + REAR_CLOSE_TIMEOUT_MS
        handler.post(object : Runnable {
            override fun run() {
                if (!launched && !rearClosing && rearWanted) {
                    launched = true
                    launchRear(context, display)
                    deadline = now() + REAR_OPEN_TIMEOUT_MS
                }
                if (launched && RearScreenActivity.isShowing) {
                    watchRear(context)
                    result.success(true)
                } else if (now() >= deadline || !rearWanted) {
                    close(RearDisplays.REAR_KEY)
                    result.success(false)
                } else {
                    handler.postDelayed(this, 200)
                }
            }
        })
    }

    private fun launchRear(context: Context, display: Display) {
        lastRearLaunch = now()
        RearScreenActivity.launchOn(activity.get() ?: context, display.displayId)
    }

    private var rearWatch: Runnable? = null

    /**
     * HyperOS puts its clock back on the rear display when it dozes. Bring the
     * lyrics back while Flutify is in front; from the background the system
     * would refuse the launch anyway.
     */
    private fun watchRear(context: Context) {
        if (rearWatch != null) return
        val watch = object : Runnable {
            override fun run() {
                if (!rearWanted) {
                    rearWatch = null
                    return
                }
                val inFront = activity.get()?.lifecycle?.currentState
                    ?.isAtLeast(Lifecycle.State.RESUMED) == true
                if (inFront && !RearScreenActivity.isShowing &&
                    now() - lastRearLaunch > REAR_LAUNCH_PAUSE_MS
                ) {
                    RearDisplays.find(context).firstOrNull { it.rear }
                        ?.let { launchRear(context, it.display) }
                }
                handler.postDelayed(this, REAR_CHECK_MS)
            }
        }
        rearWatch = watch
        handler.postDelayed(watch, REAR_CHECK_MS)
    }

    /** Also reached when it was started with adb. */
    internal fun onRearOpened() {
        rearWanted = true
        activity.get()?.applicationContext?.let { watchRear(it) }
    }

    internal fun onRearClosed() {
        // When the app closed it, it may already want it back.
        if (!rearClosing) rearWanted = false
        rearClosing = false
        release(RearDisplays.REAR_KEY)
        // Also after the app's own close: a late "ready" may have come between.
        channel?.invokeMethod("closed", RearDisplays.REAR_KEY)
    }

    private fun close(key: String) {
        if (key == RearDisplays.REAR_KEY) {
            rearWanted = false
            // Otherwise released when the activity is gone.
            if (RearScreenActivity.finishRunning()) rearClosing = true else release(key)
            return
        }
        presentations.remove(key)?.apply {
            setOnDismissListener(null)
            dismiss()
        }
        release(key)
    }

    private fun lost(key: String) {
        if (key !in presentations) return
        close(key)
        channel?.invokeMethod("closed", key)
    }

    // ---- Mirrors ----

    internal fun mirror(context: Context, key: String): SuperScreenMirror =
        mirrors.getOrPut(key) { SuperScreenMirror(context, key, ::onMirrorCall) }

    private fun release(key: String) {
        val mirror = mirrors.remove(key) ?: return
        // Its view may still be on the way out of the window.
        handler.post { mirror.destroy() }
    }

    private fun onMirrorCall(key: String, method: String, argument: Any?) {
        when (method) {
            "ready" -> {
                mirrors[key]?.ready = true
                announce()
            }
            "command" ->
                if (channel != null) {
                    channel?.invokeMethod("command", argument)
                } else if (argument == "exit" && key == RearDisplays.REAR_KEY) {
                    // Started with adb while Flutify itself isn't running.
                    RearScreenActivity.finishRunning()
                }
        }
    }

    /**
     * Tells the app about mirrors that wait for content. The app asks for the
     * displays when it starts, so a mirror opened before that is found too.
     */
    private fun announce() {
        val channel = channel ?: return
        for (mirror in mirrors.values) {
            if (!mirror.ready || mirror.announced) continue
            mirror.announced = true
            channel.invokeMethod("ready", mirror.key)
        }
    }

    private fun now() = android.os.SystemClock.elapsedRealtime()
}

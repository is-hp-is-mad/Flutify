package com.flutify.music.flutify_app.superscreen

import android.app.Presentation
import android.content.Context
import android.os.Bundle
import android.view.Display
import android.view.ViewGroup
import android.view.WindowManager
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * The engine behind one other display. It runs the same `main` with an
 * argument that makes it draw only the lyrics, and has no plugins.
 */
internal class SuperScreenMirror(
    context: Context,
    val key: String,
    onCall: (key: String, method: String, argument: Any?) -> Unit,
) {
    val engine = FlutterEngine(context.applicationContext, null, false)
    private val channel =
        MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/super_screen_mirror")

    /** The Dart side listens. */
    var ready = false

    /** The app knows about this display. */
    var announced = false

    init {
        channel.setMethodCallHandler { call, result ->
            onCall(key, call.method, call.arguments)
            result.success(null)
        }
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
            listOf("--super-screen-mirror"),
        )
    }

    fun send(message: Any?) = channel.invokeMethod("message", message)

    fun destroy() {
        channel.setMethodCallHandler(null)
        engine.destroy()
    }
}

/** Shows a mirror on an external display (HDMI, USB-C, cast). */
internal class SuperScreenPresentation(
    context: Context,
    display: Display,
    private val mirror: SuperScreenMirror,
) : Presentation(context, display) {
    private var view: FlutterView? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window?.apply {
            setBackgroundDrawableResource(android.R.color.black)
            addFlags(
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_FULLSCREEN,
            )
        }
        val view = FlutterView(context)
        this.view = view
        setContentView(
            view,
            ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            ),
        )
    }

    override fun onStart() {
        super.onStart()
        view?.attachToFlutterEngine(mirror.engine)
        mirror.engine.lifecycleChannel.appIsResumed()
    }

    override fun onStop() {
        mirror.engine.lifecycleChannel.appIsPaused()
        view?.detachFromFlutterEngine()
        super.onStop()
    }
}

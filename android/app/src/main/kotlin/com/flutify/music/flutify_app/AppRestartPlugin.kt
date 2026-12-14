package com.flutify.music.flutify_app

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Process
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * "Restart" on the startup failure page: kills the whole process and reopens
 * the app.
 *
 * The activity and the background media service share one cached engine, so
 * after swiping the UI away the process is often still alive, and reopening
 * reattaches to the same stuck engine without re-running Dart main. This uses
 * [RestartActivity] in a separate process to kill the main process and then
 * relaunch the launcher activity, guaranteeing a true cold start next time.
 */
object AppRestartPlugin {
    fun register(engine: FlutterEngine, activity: MainActivity) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "flutify/app_restart")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "restart" -> {
                        result.success(null)
                        activity.runOnUiThread {
                            val intent = Intent(activity, RestartActivity::class.java)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                .putExtra(RestartActivity.EXTRA_MAIN_PID, Process.myPid())
                            activity.startActivity(intent)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}

/**
 * Runs in the `:restart` process (see AndroidManifest): kills the main
 * process, reopens the app, then exits itself.
 */
class RestartActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val mainPid = intent.getIntExtra(EXTRA_MAIN_PID, -1)
        if (mainPid > 0 && mainPid != Process.myPid()) {
            Process.killProcess(mainPid)
        }
        packageManager.getLaunchIntentForPackage(packageName)?.let { launch ->
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            startActivity(launch)
        }
        finish()
        Runtime.getRuntime().exit(0)
    }

    companion object {
        const val EXTRA_MAIN_PID = "main_pid"
    }
}

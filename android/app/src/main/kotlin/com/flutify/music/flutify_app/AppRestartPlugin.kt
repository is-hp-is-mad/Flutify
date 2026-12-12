package com.flutify.music.flutify_app

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Process
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 启动失败页的「重新启动」：结束整个进程再打开应用。
 *
 * Activity 和后台媒体服务共用一个缓存引擎，划掉界面后进程常常还活着，重新点开接上的还是那个
 * 卡住的引擎，Dart main 不会重跑。这里借一个独立进程里的 [RestartActivity] 结束主进程、
 * 再拉起启动页，保证下一次是真正的冷启动。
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

/** 运行在 `:restart` 进程（见 AndroidManifest）：结束主进程后重新打开应用，然后自己退出。 */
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

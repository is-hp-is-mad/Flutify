package com.flutify.music.flutify_app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Provides a user-accessible log and debug audio directory on Android
 * (`Download/Flutify/logs` when storage permission is granted, falling back to
 * the app's external files directory `Android/data/<pkg>/files/logs`).
 */
class LogStoragePlugin private constructor(private val activity: Activity) :
    MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "com.flutify/log_storage"
        private const val REQ_WRITE_STORAGE = 4092

        fun register(engine: FlutterEngine, activity: Activity) {
            val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            channel.setMethodCallHandler(LogStoragePlugin(activity))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getLogStorageInfo" -> result.success(buildStorageInfo())
            "requestStoragePermission" -> {
                requestStoragePermission()
                result.success(hasPublicStoragePermission())
            }
            else -> result.notImplemented()
        }
    }

    private fun hasPublicStoragePermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.WRITE_EXTERNAL_STORAGE,
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun publicBaseDir(): File {
        val downloads = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS,
        )
        return File(downloads, "Flutify")
    }

    private fun fallbackBaseDir(): File {
        return activity.getExternalFilesDir(null) ?: activity.filesDir
    }

    private fun buildStorageInfo(): Map<String, Any> {
        val granted = hasPublicStoragePermission()
        val pubBase = publicBaseDir()
        val fbBase = fallbackBaseDir()
        val activeBase = if (granted) pubBase else fbBase
        return mapOf(
            "hasPermission" to granted,
            "publicLogPath" to File(pubBase, "logs").absolutePath,
            "publicDebugOggPath" to File(pubBase, "debug_ogg").absolutePath,
            "fallbackLogPath" to File(fbBase, "logs").absolutePath,
            "fallbackDebugOggPath" to File(fbBase, "debug_ogg").absolutePath,
            "activeLogPath" to File(activeBase, "logs").absolutePath,
            "activeDebugOggPath" to File(activeBase, "debug_ogg").absolutePath,
        )
    }

    private fun requestStoragePermission() {
        if (hasPublicStoragePermission()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                    data = Uri.parse("package:${activity.packageName}")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(intent)
            } catch (_: Exception) {
                try {
                    val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    activity.startActivity(fallback)
                } catch (_: Exception) {
                }
            }
        } else {
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                REQ_WRITE_STORAGE,
            )
        }
    }
}

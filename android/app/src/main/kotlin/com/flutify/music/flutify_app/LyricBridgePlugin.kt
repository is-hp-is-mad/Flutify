package com.flutify.music.flutify_app

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.bluetooth.BluetoothA2dp
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Native bridge for showing lyrics outside the app:
 * - Flyme status bar lyrics: writes the current lyric line into the ticker of
 *   audio_service's playback notification and adds Flyme's "always show
 *   ticker / update ticker only" flags. The notification belongs to this app,
 *   so it can simply be re-posted with the same id, with no changes to
 *   audio_service; after audio_service re-posts the notification itself, the
 *   next lyric line brings the flags back.
 * - Bluetooth audio devices: listens for A2DP connection changes and reports
 *   connected devices (name / address / whether it is a car), so the Dart
 *   side can decide whether to replace the media info with lyrics (lyrics on
 *   the car head unit screen).
 * - Live lyrics on Android 16+: see [LiveLyricsNotification].
 */
class LyricBridgePlugin private constructor(activity: MainActivity) :
    EventChannel.StreamHandler {

    private val appContext = activity.applicationContext
    private var activityRef = java.lang.ref.WeakReference(activity)

    companion object {
        /**
         * Fixed id of audio_service's playback notification
         * (AudioService.NOTIFICATION_ID).
         */
        private const val AUDIO_SERVICE_NOTIFICATION_ID = 1124

        /** Flyme: always show the ticker (status bar lyrics). */
        private const val FLAG_ALWAYS_SHOW_TICKER = 0x01000000

        /**
         * Flyme: update only the ticker without re-popping the whole
         * notification.
         */
        private const val FLAG_ONLY_UPDATE_TICKER = 0x02000000

        private const val REQUEST_BLUETOOTH = 0x4C42
        private val registeredEngines = java.util.WeakHashMap<FlutterEngine, LyricBridgePlugin>()

        fun register(engine: FlutterEngine, activity: MainActivity) {
            val existing = registeredEngines[engine]
            if (existing != null) {
                existing.activityRef = java.lang.ref.WeakReference(activity)
                return
            }
            val plugin = LyricBridgePlugin(activity)
            registeredEngines[engine] = plugin
            val messenger = engine.dartExecutor.binaryMessenger
            MethodChannel(messenger, "flutify/lyric_bridge").setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "isFlyme" -> result.success(isFlyme())
                        "setTicker" -> {
                            plugin.setTicker(call.argument<String>("text"))
                            result.success(null)
                        }
                        "liveLyricsStatus" -> result.success(LiveLyricsNotification.status(plugin.appContext))
                        "allowLiveLyrics" -> {
                            plugin.activityRef.get()?.let(LiveLyricsNotification::allow)
                            result.success(null)
                        }
                        "setLiveLyrics" -> {
                            LiveLyricsNotification.update(plugin.appContext, call.arguments as? Map<*, *>)
                            result.success(null)
                        }
                        "hasBluetoothPermission" -> result.success(plugin.hasBluetoothPermission())
                        "requestBluetoothPermission" -> {
                            plugin.requestBluetoothPermission()
                            result.success(null)
                        }
                        "connectedDevices" -> plugin.queryConnected { result.success(it) }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("LYRIC_BRIDGE", e.message, null)
                }
            }
            EventChannel(messenger, "flutify/bluetooth_audio").setStreamHandler(plugin)
        }

        fun isFlyme(): Boolean {
            val display = Build.DISPLAY ?: ""
            return Build.MANUFACTURER.equals("meizu", ignoreCase = true) ||
                display.contains("flyme", ignoreCase = true)
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var receiver: BroadcastReceiver? = null

    // -------------------------------------------------------------------------
    // Flyme status bar lyrics
    // -------------------------------------------------------------------------

    private fun setTicker(text: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val manager = appContext.getSystemService(NotificationManager::class.java) ?: return
        // Only update the playback notification that is still showing; once
        // it is removed (playback stopped) it must not be posted again
        val active = manager.activeNotifications.firstOrNull {
            it.id == AUDIO_SERVICE_NOTIFICATION_ID && it.packageName == appContext.packageName
        } ?: return
        val notification: Notification = active.notification
        val lyric = text?.takeIf { it.isNotBlank() }
        notification.tickerText = lyric
        notification.flags = if (lyric != null) {
            notification.flags or FLAG_ALWAYS_SHOW_TICKER or FLAG_ONLY_UPDATE_TICKER
        } else {
            notification.flags and (FLAG_ALWAYS_SHOW_TICKER or FLAG_ONLY_UPDATE_TICKER).inv()
        }
        manager.notify(active.tag, AUDIO_SERVICE_NOTIFICATION_ID, notification)
    }

    // -------------------------------------------------------------------------
    // Bluetooth audio devices
    // -------------------------------------------------------------------------

    private fun hasBluetoothPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            ContextCompat.checkSelfPermission(appContext, Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestBluetoothPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !hasBluetoothPermission()) {
            activityRef.get()?.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), REQUEST_BLUETOOTH)
        }
    }

    private fun adapter(): BluetoothAdapter? =
        appContext.getSystemService(BluetoothManager::class.java)?.adapter

    /**
     * Currently connected A2DP devices; empty without permission or
     * Bluetooth.
     */
    private fun queryConnected(done: (List<Map<String, Any>>) -> Unit) {
        val adapter = adapter()
        if (adapter == null || !hasBluetoothPermission() || !safeEnabled(adapter)) {
            done(emptyList())
            return
        }
        val ok = adapter.getProfileProxy(appContext, object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                val devices = try {
                    proxy.connectedDevices.map(::describe)
                } catch (_: SecurityException) {
                    emptyList()
                }
                adapter.closeProfileProxy(profile, proxy)
                main.post { done(devices) }
            }

            override fun onServiceDisconnected(profile: Int) {}
        }, BluetoothProfile.A2DP)
        if (!ok) done(emptyList())
    }

    private fun safeEnabled(adapter: BluetoothAdapter): Boolean = try {
        adapter.isEnabled
    } catch (_: SecurityException) {
        false
    }

    private fun describe(device: BluetoothDevice): Map<String, Any> {
        val cls = try { device.bluetoothClass } catch (_: SecurityException) { null }
        val major = cls?.deviceClass ?: 0
        // Car audio and car hands-free kits are both treated as "car"
        val isCar = major == BluetoothClass.Device.AUDIO_VIDEO_CAR_AUDIO ||
            major == BluetoothClass.Device.AUDIO_VIDEO_HANDSFREE
        val name = try { device.name } catch (_: SecurityException) { null }
        val address = try { device.address } catch (_: SecurityException) { null }
        return mapOf(
            "address" to (address ?: ""),
            "name" to (name ?: ""),
            "isCar" to isCar,
        )
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        val r = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                // Connection state or adapter toggled: re-query the full list;
                // the Dart side only handles snapshots
                queryConnected { sink?.success(it) }
            }
        }
        receiver = r
        val filter = IntentFilter().apply {
            addAction(BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED)
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
        }
        ContextCompat.registerReceiver(appContext, r, filter, ContextCompat.RECEIVER_NOT_EXPORTED) // System broadcasts are not restricted by NOT_EXPORTED
        queryConnected { sink?.success(it) }
    }

    override fun onCancel(arguments: Any?) {
        receiver?.let { runCatching { appContext.unregisterReceiver(it) } }
        receiver = null
        sink = null
    }
}

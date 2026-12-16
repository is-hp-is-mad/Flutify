package com.flutify.music.flutify_app

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.drm.DefaultDrmSessionManager
import androidx.media3.exoplayer.drm.ExoMediaDrm
import androidx.media3.exoplayer.drm.FrameworkMediaDrm
import androidx.media3.exoplayer.drm.MediaDrmCallback
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.util.EventLogger
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.UUID

/// Native Android DRM playback plugin: ExoPlayer (Media3) + the device's
/// Widevine, audio only, no UI.
///
/// Why it exists: on some Android WebViews, EME never settles at the
/// createMediaKeys stage (confirmed on real hardware: HyperOS + WebView
/// Chrome/143), so the WebView path cannot play DRM tracks; native ExoPlayer
/// uses the system MediaDrm and is not affected. The HLS manifest, encrypted
/// m4a and license/certificate reverse proxy all reuse the local loopback
/// HTTP server of the Dart-side EmePlayer; this plugin only receives two URLs:
/// the localized m3u8 and the license proxy address (Dart has already
/// rewritten EXT-X-KEY's KEYFORMAT to the Widevine UUID form, so the manifest
/// is not tampered with here at all).
class NativeDrmPlugin(
    context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val appContext = context.applicationContext
    private val handler = Handler(Looper.getMainLooper())
    private var player: ExoPlayer? = null
    private var requestedVolume = 1f
    private var eventSink: EventChannel.EventSink? = null

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL).also {
        it.setMethodCallHandler(this)
    }
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL).also {
        it.setStreamHandler(this)
    }

    companion object {
        private const val METHOD_CHANNEL = "flutify/native_drm"
        private const val EVENT_CHANNEL = "flutify/native_drm/events"
        private const val POSITION_INTERVAL_MS = 500L
        private val registeredEngines = java.util.WeakHashMap<FlutterEngine, NativeDrmPlugin>()

        fun register(flutterEngine: FlutterEngine, context: Context): NativeDrmPlugin =
            registeredEngines.getOrPut(flutterEngine) {
                NativeDrmPlugin(context, flutterEngine.dartExecutor.binaryMessenger)
            }
    }

    // ---- MethodChannel ----
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "play" -> {
                    val hlsUrl = call.argument<String>("hlsUrl")
                    val licenseUrl = call.argument<String>("licenseUrl")
                    val provisionUrl = call.argument<String>("provisionUrl")
                    if (hlsUrl.isNullOrEmpty() || licenseUrl.isNullOrEmpty() || provisionUrl.isNullOrEmpty()) {
                        result.error("ndrm_args", "play 需要 hlsUrl / licenseUrl / provisionUrl", null)
                        return
                    }
                    val autoplay = call.argument<Boolean>("autoplay") ?: true
                    val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    play(hlsUrl, licenseUrl, provisionUrl, autoplay, positionMs)
                    result.success(null)
                }
                "pause" -> { player?.pause(); result.success(null) }
                "resume" -> { player?.play(); result.success(null) }
                "seek" -> {
                    val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    player?.seekTo(positionMs)
                    // The ticker only runs while playing: report the new
                    // position of a paused player right away.
                    sendPosition()
                    result.success(null)
                }
                "setVolume" -> {
                    val volume = call.argument<Number>("volume")?.toFloat() ?: 1f
                    requestedVolume = volume.coerceIn(0f, 1f)
                    player?.volume = requestedVolume
                    result.success(null)
                }
                "stop" -> { stopPlayback(); result.success(null) }
                "dispose" -> { release(); result.success(null) }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("ndrm", e.message, null)
        }
    }

    /// Plays one track: loopback HLS (EXT-X-BYTERANGE pointing at the local
    /// encrypted m4a) + Widevine.
    /// The DRM chain is assembled by hand (not via drmConfiguration's default
    /// HttpMediaDrmCallback): license and provisioning requests are all POSTed
    /// to the Dart loopback proxy. The device CDM needs provisioning, and its
    /// built-in Google provisioning address is blocked on the user's network
    /// (silent retries, never returns).
    /// KEYFORMAT in the manifest is already the Widevine UUID; the DRM scheme
    /// is detected from HLS EXT-X-KEY.
    /// Track changes reuse the same instance (stop + clearMediaItems, then
    /// setMediaItem again).
    private fun play(hlsUrl: String, licenseUrl: String, provisionUrl: String,
                     autoplay: Boolean, positionMs: Long) {
        val p = ensurePlayer()
        drmCallback.licenseUrl = licenseUrl
        drmCallback.provisionUrl = provisionUrl
        p.stop()
        p.clearMediaItems()
        val item = MediaItem.Builder()
            .setUri(hlsUrl)
            .setMimeType(MimeTypes.APPLICATION_M3U8)
            .build()
        // Set the intent before prepare: a revoked transfer must never briefly play.
        p.playWhenReady = autoplay
        p.setMediaItem(item, positionMs.coerceAtLeast(0L))
        p.prepare()
    }

    /// All DRM requests go through the Dart loopback proxy; the URL is the
    /// same for every track, so updating it in play() is enough (no
    /// concurrency: it is assigned before prepare)
    private val drmCallback = RelayDrmCallback()
    private val drmManager by lazy {
        DefaultDrmSessionManager.Builder()
            .setUuidAndExoMediaDrmProvider(C.WIDEVINE_UUID, FrameworkMediaDrm.DEFAULT_PROVIDER)
            .build(drmCallback)
    }

    private fun ensurePlayer(): ExoPlayer {
        player?.let { return it }
        val p = ExoPlayer.Builder(appContext)
            .setMediaSourceFactory(
                HlsMediaSource.Factory(DefaultHttpDataSource.Factory())
                    .setDrmSessionManagerProvider { drmManager }
            )
            // USAGE_MEDIA lets the system manage audio focus; audio-only
            // playback, so no screen wake lock
            .setAudioAttributes(AudioAttributes.DEFAULT, true)
            .setHandleAudioBecomingNoisy(true)
            .build()
        // Diagnostics: log every loader/DRM event (drmSessionAcquired/
        // drmKeysLoaded/drmSessionManagerError/loadError etc.), with an ndrm
        // prefix on the logcat tag
        p.addAnalyticsListener(EventLogger(null, "ndrm"))
        p.volume = requestedVolume
        p.addListener(playerListener)
        player = p
        return p
    }

    /// DRM callback: license / provisioning requests are POSTed to the Dart
    /// loopback proxy (HttpURLConnection, synchronous and blocking; MediaDrm
    /// calls these methods on a worker thread, so no thread hop is needed; the
    /// Dart side follows the app's proxy policy for outbound requests).
    private class RelayDrmCallback : MediaDrmCallback {
        var licenseUrl: String = ""
        var provisionUrl: String = ""

        override fun executeKeyRequest(uuid: UUID, request: ExoMediaDrm.KeyRequest): MediaDrmCallback.Response {
            return MediaDrmCallback.Response(post(licenseUrl, request.data))
        }

        override fun executeProvisionRequest(uuid: UUID, request: ExoMediaDrm.ProvisionRequest): MediaDrmCallback.Response {
            // Widevine convention (same as ExoPlayer's built-in
            // HttpMediaDrmCallback): the provision data is an ASCII string
            // appended to the target URL as the signedRequest query parameter,
            // with an empty POST body
            val dataString = String(request.data, Charsets.UTF_8)
            val target = if (!request.defaultUrl.isNullOrEmpty()) {
                val joiner = if (request.defaultUrl.contains("?")) "&signedRequest=" else "?signedRequest="
                request.defaultUrl + joiner + dataString
            } else {
                // Legacy CDMs have no defaultUrl: fall back to the license
                // address + signedRequest
                "$licenseUrl?signedRequest=$dataString"
            }
            return MediaDrmCallback.Response(post(provisionUrl + "?target=" + URLEncoder.encode(target, "UTF-8"), ByteArray(0)))
        }

        /// POSTs the body as is and returns the full response; non-2xx throws
        /// an exception carrying the status code and error body (first 200B)
        private fun post(url: String, body: ByteArray): ByteArray {
            val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15000
                readTimeout = 15000
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("Content-Type", "application/octet-stream")
            }
            try {
                conn.outputStream.use { it.write(body) }
                val code = conn.responseCode
                if (code in 200..299) {
                    return conn.inputStream.use { it.readBytes() }
                }
                val errBytes = runCatching { conn.errorStream?.use { it.readBytes() } }.getOrNull()
                val errText = errBytes?.let { String(it, 0, minOf(it.size, 200)) }.orEmpty()
                throw IOException("DRM 反代 HTTP $code $errText")
            } finally {
                conn.disconnect()
            }
        }
    }

    private fun stopPlayback() {
        player?.let {
            it.stop()
            it.clearMediaItems()
        }
    }

    private fun release() {
        handler.removeCallbacks(positionTicker)
        tickerRunning = false
        player?.release()
        player = null
    }

    // ---- EventChannel ----
    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun send(payload: Map<String, Any?>) {
        eventSink?.success(payload)
    }

    private val playerListener = object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) = sendState()

        override fun onIsPlayingChanged(isPlaying: Boolean) = sendState()

        // A pause while playback is suppressed (for example during a call)
        // does not change isPlaying, so the intent is reported on its own.
        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) = sendState()

        override fun onPositionDiscontinuity(
            oldPosition: Player.PositionInfo,
            newPosition: Player.PositionInfo,
            reason: Int,
        ) = sendPosition()

        override fun onPlayerError(error: PlaybackException) {
            val cause = error.cause
            // DrmSession-level exceptions often have two levels of cause
            // (DrmSessionException -> the underlying IO exception from
            // HttpDrmCallback)
            val deep = cause?.cause?.message?.let { " <- $it" } ?: ""
            send(
                mapOf(
                    "type" to "error",
                    "code" to error.errorCode,
                    // The cause usually carries the real reason
                    // (DrmSessionException / HTTP 500 etc.)
                    "message" to (error.errorCodeName + ": " + (cause?.message ?: error.message ?: "unknown") + deep),
                )
            )
        }

        private fun sendState() {
            val p = player ?: return
            val name = when (p.playbackState) {
                Player.STATE_BUFFERING -> "buffering"
                Player.STATE_READY -> "ready"
                Player.STATE_ENDED -> "ended"
                else -> "idle"
            }
            send(
                mapOf(
                    "type" to "state",
                    "state" to name,
                    "playing" to p.isPlaying,
                    // Still meant to play, but held back by the system: a
                    // transient audio focus loss (call, voice message). The
                    // Dart side keeps the session playing so the Android
                    // media service stays in the foreground.
                    "suppressed" to (p.playWhenReady &&
                        p.playbackSuppressionReason != Player.PLAYBACK_SUPPRESSION_REASON_NONE),
                )
            )
            sendPosition()
            syncTicker()
        }
    }

    private fun sendPosition() {
        val p = player ?: return
        send(
            mapOf(
                "type" to "position",
                "position" to p.currentPosition,
                "duration" to if (p.duration == C.TIME_UNSET) 0L else p.duration,
            )
        )
    }

    /// Position updates are only needed while the position moves; a paused
    /// player would otherwise wake the main thread twice a second.
    private var tickerRunning = false

    private fun syncTicker() {
        val want = player?.isPlaying == true
        if (want && !tickerRunning) {
            tickerRunning = true
            handler.postDelayed(positionTicker, POSITION_INTERVAL_MS)
        } else if (!want && tickerRunning) {
            tickerRunning = false
            handler.removeCallbacks(positionTicker)
        }
    }

    private val positionTicker = object : Runnable {
        override fun run() {
            if (!tickerRunning) return
            sendPosition()
            handler.postDelayed(this, POSITION_INTERVAL_MS)
        }
    }
}

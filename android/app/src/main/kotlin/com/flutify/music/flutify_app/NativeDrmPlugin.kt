package com.flutify.music.flutify_app

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaDrm
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.drm.DefaultDrmSessionManager
import androidx.media3.exoplayer.drm.ExoMediaDrm
import androidx.media3.exoplayer.drm.FrameworkMediaDrm
import androidx.media3.exoplayer.drm.MediaDrmCallback
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.LoadEventInfo
import androidx.media3.exoplayer.source.MediaLoadData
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
    private val equalizer = EqualizerProcessor()
    private val sessionEqualizer = SessionEqualizer()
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

        /// Error code of a play call refused because the device has no
        /// Widevine CDM; the Dart side maps it to "device can't decrypt".
        private const val WIDEVINE_MISSING = "ndrm_widevine_missing"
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
                    // Without a Widevine CDM, ExoPlayer drops the encrypted
                    // audio track and its clock runs on in silence: the
                    // progress bar moves while nothing is heard (issue #133,
                    // an Android 11 car head unit). Refuse up front so Dart
                    // shows that the device can't decrypt.
                    if (!widevineSupported) {
                        result.error(WIDEVINE_MISSING, "Widevine is not available on this device", null)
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
                "setEqualizer" -> {
                    equalizer.set(call.argument<Map<String, Any?>>("curve"))
                    result.success(null)
                }
                "setSessionEqualizer" -> {
                    sessionEqualizer.set(call.argument<Int>("session"), call.argument<Map<String, Any?>>("curve"))
                    result.success(null)
                }
                "isWidevineSupported" -> { result.success(widevineSupported) }
                "stop" -> { stopPlayback(); result.success(null) }
                "dispose" -> { release(); sessionEqualizer.set(null, null); result.success(null) }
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
        diagnostics.onNewTrack()
        sendLog(describeAudioOutput())
        val item = MediaItem.Builder()
            .setUri(hlsUrl)
            .setMimeType(MimeTypes.APPLICATION_M3U8)
            .build()
        // Set the intent before prepare: a revoked transfer must never briefly play.
        p.playWhenReady = autoplay
        p.setMediaItem(item, positionMs.coerceAtLeast(0L))
        p.prepare()
    }

    /// Whether the system has a Widevine CDM at all (some car head units and
    /// stripped-down ROMs ship without one). Checked once per process.
    private val widevineSupported: Boolean by lazy {
        try {
            MediaDrm.isCryptoSchemeSupported(C.WIDEVINE_UUID)
        } catch (e: Exception) {
            false
        }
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
        // The audio sink is wrapped so the lyrics background can follow the
        // beat of the decoded audio (RhythmTap); it only reads the PCM, and
        // only while a lyrics background with rhythm turned on is open.
        val renderers = object : DefaultRenderersFactory(appContext) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioOutputPlaybackParams: Boolean,
            ): AudioSink = RhythmTapAudioSink(
                // As in the base class, with the equalizer added
                DefaultAudioSink.Builder(context)
                    .setEnableFloatOutput(enableFloatOutput)
                    .setEnableAudioOutputPlaybackParameters(enableAudioOutputPlaybackParams)
                    .setAudioProcessors(arrayOf(equalizer))
                    .build()
            )
        }
        val p = ExoPlayer.Builder(appContext, renderers)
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
        // The same DRM / decoder / audio output events, forwarded to the app's
        // diagnostic log (logcat is out of reach for most users).
        p.addAnalyticsListener(diagnostics)
        sendLog(describeWidevine())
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
                // The proxy holds a rate-limited license request for up to
                // 15 s before sending it: giving up earlier would only ask
                // again while the first request is still on its way
                readTimeout = 40000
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

    /// One diagnostic line for the Dart file log. Callers only pass
    /// device / codec / DRM state and loopback addresses, never license
    /// bodies, keys or tokens.
    private fun sendLog(message: String) {
        handler.post { send(mapOf("type" to "log", "message" to message)) }
    }

    /// Widevine security level, version and vendor of this device: tells a
    /// shared log whether the CDM is L1 or L3 and how old it is.
    private fun describeWidevine(): String = try {
        val drm = MediaDrm(C.WIDEVINE_UUID)
        try {
            "Widevine: level=${drm.getPropertyString("securityLevel")} " +
                "version=${drm.getPropertyString(MediaDrm.PROPERTY_VERSION)} " +
                "vendor=${drm.getPropertyString(MediaDrm.PROPERTY_VENDOR)} " +
                "sdk=${Build.VERSION.SDK_INT} device=${Build.MANUFACTURER} ${Build.MODEL}"
        } finally {
            if (Build.VERSION.SDK_INT >= 28) drm.close() else @Suppress("DEPRECATION") drm.release()
        }
    } catch (e: Exception) {
        "Widevine: unavailable (${e.javaClass.simpleName}: ${e.message})"
    }

    /// Media stream volume and the current output devices, logged per track:
    /// separates "the player is silent" from "the system routes it nowhere".
    private fun describeAudioOutput(): String = try {
        val am = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val volume = am.getStreamVolume(AudioManager.STREAM_MUSIC)
        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        val muted = if (Build.VERSION.SDK_INT >= 23) am.isStreamMute(AudioManager.STREAM_MUSIC) else false
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .joinToString(",") { audioDeviceName(it.type) }
        "audio output: musicVolume=$volume/$max muted=$muted appVolume=$requestedVolume outputs=[$outputs]"
    } catch (e: Exception) {
        "audio output: unavailable (${e.javaClass.simpleName}: ${e.message})"
    }

    private fun audioDeviceName(type: Int): String = when (type) {
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "earpiece"
        AudioDeviceInfo.TYPE_WIRED_HEADSET -> "wiredHeadset"
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "wiredHeadphones"
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "bluetoothA2dp"
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bluetoothSco"
        AudioDeviceInfo.TYPE_USB_DEVICE -> "usbDevice"
        AudioDeviceInfo.TYPE_USB_HEADSET -> "usbHeadset"
        AudioDeviceInfo.TYPE_HDMI -> "hdmi"
        AudioDeviceInfo.TYPE_BUS -> "bus"
        AudioDeviceInfo.TYPE_TELEPHONY -> "telephony"
        else -> "type$type"
    }

    /// Forwards DRM, decoder and audio-sink events (including the non-fatal
    /// ones that never reach onPlayerError) to the Dart diagnostic log.
    private val diagnostics = object : AnalyticsListener {
        private var underruns = 0
        private var advancingLogged = false

        fun onNewTrack() {
            underruns = 0
            advancingLogged = false
        }

        override fun onDrmSessionAcquired(eventTime: AnalyticsListener.EventTime, state: Int) =
            sendLog("drm session acquired (state=$state)")

        override fun onDrmKeysLoaded(eventTime: AnalyticsListener.EventTime) =
            sendLog("drm keys loaded")

        override fun onDrmSessionManagerError(eventTime: AnalyticsListener.EventTime, error: Exception) =
            sendLog("drm error: ${describe(error)}")

        override fun onAudioInputFormatChanged(
            eventTime: AnalyticsListener.EventTime,
            format: Format,
            decoderReuseEvaluation: DecoderReuseEvaluation?,
        ) = sendLog(
            "audio format: ${format.sampleMimeType} codecs=${format.codecs} " +
                "${format.sampleRate}Hz ch=${format.channelCount} encrypted=${format.drmInitData != null}"
        )

        override fun onAudioDecoderInitialized(
            eventTime: AnalyticsListener.EventTime,
            decoderName: String,
            initializedTimestampMs: Long,
            initializationDurationMs: Long,
        ) = sendLog("audio decoder: $decoderName (${initializationDurationMs}ms)")

        override fun onAudioCodecError(eventTime: AnalyticsListener.EventTime, audioCodecError: Exception) =
            sendLog("audio codec error: ${describe(audioCodecError)}")

        override fun onAudioSinkError(eventTime: AnalyticsListener.EventTime, audioSinkError: Exception) =
            sendLog("audio sink error: ${describe(audioSinkError)}")

        override fun onAudioTrackInitialized(
            eventTime: AnalyticsListener.EventTime,
            audioTrackConfig: AudioSink.AudioTrackConfig,
        ) = sendLog(
            "audio track: encoding=${audioTrackConfig.encoding} ${audioTrackConfig.sampleRate}Hz " +
                "channelConfig=${audioTrackConfig.channelConfig} offload=${audioTrackConfig.offload} " +
                "tunneling=${audioTrackConfig.tunneling} buffer=${audioTrackConfig.bufferSize}"
        )

        override fun onAudioPositionAdvancing(eventTime: AnalyticsListener.EventTime, playoutStartSystemTimeMs: Long) {
            if (advancingLogged) return
            advancingLogged = true
            sendLog("audio output advancing")
        }

        override fun onAudioUnderrun(
            eventTime: AnalyticsListener.EventTime,
            bufferSize: Int,
            bufferSizeMs: Long,
            elapsedSinceLastFeedMs: Long,
        ) {
            underruns += 1
            if (underruns <= 3) {
                sendLog("audio underrun #$underruns (buffer ${bufferSizeMs}ms, ${elapsedSinceLastFeedMs}ms since last feed)")
            }
        }

        override fun onAudioSessionIdChanged(eventTime: AnalyticsListener.EventTime, audioSessionId: Int) =
            sendLog("audio session $audioSessionId")

        override fun onVolumeChanged(eventTime: AnalyticsListener.EventTime, volume: Float) =
            sendLog("player volume $volume")

        override fun onPlaybackSuppressionReasonChanged(eventTime: AnalyticsListener.EventTime, playbackSuppressionReason: Int) =
            sendLog("playback suppression reason $playbackSuppressionReason")

        override fun onPlayWhenReadyChanged(eventTime: AnalyticsListener.EventTime, playWhenReady: Boolean, reason: Int) =
            sendLog("playWhenReady=$playWhenReady (reason=$reason)")

        override fun onLoadError(
            eventTime: AnalyticsListener.EventTime,
            loadEventInfo: LoadEventInfo,
            mediaLoadData: MediaLoadData,
            error: IOException,
            wasCanceled: Boolean,
        ) = sendLog("load error ${loadEventInfo.uri.path}: ${describe(error)}")

        private fun describe(e: Throwable): String {
            val parts = mutableListOf<String>()
            var cur: Throwable? = e
            var depth = 0
            while (cur != null && depth < 3) {
                parts += "${cur.javaClass.simpleName}: ${cur.message ?: ""}".trim()
                cur = cur.cause
                depth += 1
            }
            return parts.joinToString(" <- ").take(400)
        }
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

        // Safety net for the same silent failure when the CDM exists but can't
        // handle this stream (or the decoder can't): no audio track gets
        // selected, and ExoPlayer would just let the clock run without sound.
        override fun onTracksChanged(tracks: Tracks) {
            val audio = tracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
            if (audio.isEmpty() || audio.any { it.isSelected }) return
            // A track the renderer could play but that isn't selected yet is
            // not this failure.
            if (audio.any { group -> (0 until group.length).any { group.isTrackSupported(it, true) } }) return
            val drmUnsupported = audio.any { group ->
                (0 until group.length).any { group.getTrackSupport(it) == C.FORMAT_UNSUPPORTED_DRM }
            }
            val reason = if (drmUnsupported) "DRM scheme not supported" else "no playable audio track"
            sendLog("audio track not selected: $reason")
            send(
                mapOf(
                    "type" to "error",
                    "code" to if (drmUnsupported) {
                        PlaybackException.ERROR_CODE_DRM_SCHEME_UNSUPPORTED
                    } else {
                        PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
                    },
                    "message" to reason,
                    "widevineMissing" to drmUnsupported,
                )
            )
            player?.let {
                it.stop()
                it.clearMediaItems()
            }
        }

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

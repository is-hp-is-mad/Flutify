package com.flutify.music.flutify_app

import android.content.Context
import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.mp4.FragmentedMp4Extractor
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File

/// Animated video in the artist page header: ExoPlayer hardware-decodes
/// straight into a Flutter texture, muted and looping.
///
/// This used to play a base64 video in an embedded WebView; platform view
/// composition plus transcoding the whole clip dropped frames while scrolling.
/// The texture is composited in the same layer as the rest of the page, and
/// pause / resume is just a player state change.
/// Each instance owns one player and one cache file, both cleaned up on
/// `dispose`.
class MotionVideoPlugin private constructor(
    private val context: Context,
    private val textures: TextureRegistry,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {

    private val videos = mutableMapOf<Long, Video>()
    private val cacheDir = File(context.cacheDir, "motion_video")

    companion object {
        private const val CHANNEL = "com.flutify/motion_video"

        // Apple Music's HLS fMP4 often starts its clock at 10s. When playing
        // it as a local short clip, ignore tfdt and accumulate sample durations
        // from 0; otherwise the first frame shows early, then waits 10s, and
        // every loop waits again.
        // Seeking resets the fragment decode time, so the first play and loops
        // within the original player share the same timeline.
        internal fun extractorsFactory() = DefaultExtractorsFactory()
            .setFragmentedMp4ExtractorFlags(
                FragmentedMp4Extractor.FLAG_WORKAROUND_IGNORE_TFDT_BOX,
            )

        fun register(flutterEngine: FlutterEngine, context: Context): MotionVideoPlugin {
            val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            val plugin = MotionVideoPlugin(
                context.applicationContext,
                flutterEngine.renderer,
                channel,
            )
            channel.setMethodCallHandler(plugin)
            // Cache left behind by a previous process that exited abnormally
            plugin.cacheDir.deleteRecursively()
            return plugin
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "create" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val url = call.argument<String>("url")
                    if ((bytes == null || bytes.isEmpty()) && url.isNullOrEmpty()) {
                        result.error("motion_video_args", "create 需要 bytes 或 url", null)
                        return
                    }
                    val playing = call.argument<Boolean>("playing") ?: true
                    result.success(create(bytes, url, playing))
                }
                "setPlaying" -> {
                    val video = videos[call.argument<Number>("id")?.toLong()]
                    video?.player?.playWhenReady = call.argument<Boolean>("playing") ?: true
                    result.success(null)
                }
                "dispose" -> {
                    videos.remove(call.argument<Number>("id")?.toLong())?.release()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("motion_video", e.message, null)
        }
    }

    private fun create(bytes: ByteArray?, url: String?, playing: Boolean): Long {
        val producer = textures.createSurfaceProducer()
        val id = producer.id()
        val file: File?
        val mediaUri: Uri
        if (bytes != null && bytes.isNotEmpty()) {
            cacheDir.mkdirs()
            file = File(cacheDir, "$id.mp4")
            file.writeBytes(bytes)
            mediaUri = Uri.fromFile(file)
        } else {
            file = null
            mediaUri = Uri.parse(url!!)
        }

        val player = ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(context, extractorsFactory()))
            .build()
        // Video only: do not decode the audio track or take audio focus (must
        // not interrupt the music that is playing)
        player.trackSelectionParameters = player.trackSelectionParameters
            .buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
            .build()
        player.volume = 0f
        player.repeatMode = Player.REPEAT_MODE_ONE
        player.setVideoSurface(producer.surface)

        val video = Video(producer, player, file)
        videos[id] = video

        // The Surface is reclaimed when the app goes to the background; swap
        // in a new one on return
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() {
                if (videos[id] === video) player.setVideoSurface(producer.surface)
            }

            override fun onSurfaceCleanup() {
                if (videos[id] === video) player.setVideoSurface(null)
            }
        })

        player.addListener(object : Player.Listener {
            override fun onVideoSizeChanged(size: VideoSize) {
                if (size.width <= 0 || size.height <= 0 || videos[id] !== video) return
                producer.setSize(size.width, size.height)
                channel.invokeMethod(
                    "size",
                    mapOf("id" to id, "width" to size.width, "height" to size.height),
                )
            }

            override fun onRenderedFirstFrame() {
                if (videos[id] === video) channel.invokeMethod("ready", mapOf("id" to id))
            }

            override fun onPlayerError(error: PlaybackException) {
                if (videos[id] === video) {
                    channel.invokeMethod("error", mapOf("id" to id, "message" to error.message))
                }
            }
        })

        player.setMediaItem(MediaItem.fromUri(mediaUri))
        player.playWhenReady = playing
        player.prepare()
        return id
    }

    private class Video(
        val producer: TextureRegistry.SurfaceProducer,
        val player: ExoPlayer,
        val file: File?,
    ) {
        fun release() {
            player.release()
            producer.release()
            file?.delete()
        }
    }
}

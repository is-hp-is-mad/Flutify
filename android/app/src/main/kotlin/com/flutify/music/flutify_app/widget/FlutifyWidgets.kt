package com.flutify.music.flutify_app.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceId
import androidx.glance.GlanceTheme
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import com.flutify.music.flutify_app.widget.ui.AlbumCardLayout
import com.flutify.music.flutify_app.widget.ui.CoverLayout
import com.flutify.music.flutify_app.widget.ui.NowPlayingLayout
import com.flutify.music.flutify_app.widget.ui.UpNextLayout

/**
 * Shared widget skeleton:
 * - subscribes to [WidgetStateStore.flow] inside the composition, so state
 *   changes recompose while the session is kept alive (the root cause of the
 *   phase-one "track change / play-pause icon doesn't update" bugs);
 * - SizeMode.Responsive: every size layout is handed to the launcher at once,
 *   so on 31+ resizing switches directly instead of stretching the old image
 *   before redrawing;
 * - the cover is pre-decoded before the first frame, after which
 *   WidgetBridgePlugin decodes it before writing state, and the composition
 *   only peeks.
 */
abstract class FlutifyGlanceWidget : GlanceAppWidget() {

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val store = WidgetStateStore.flow(context)
        ArtworkCache.load(store.value.coverPath)
        provideContent {
            val state by store.collectAsState()
            val shown = state.withPauseTimeout()
            GlanceTheme {
                Content(shown, ArtworkCache.peek(shown.coverPath))
            }
        }
    }

    @Composable
    abstract fun Content(state: WidgetState, art: Artwork?)
}

/**
 * Playback bar (a horizontal bar like Apple Music's Now Playing, 4x1 by
 * default). The class name is kept from phase one so existing instances keep
 * working.
 */
class NowPlayingWidget : FlutifyGlanceWidget() {
    override val sizeMode = SizeMode.Responsive(
        setOf(
            DpSize(110.dp, 48.dp), DpSize(180.dp, 48.dp), DpSize(250.dp, 48.dp),
            DpSize(110.dp, 100.dp), DpSize(180.dp, 100.dp), DpSize(250.dp, 100.dp),
        ),
    )

    @Composable
    override fun Content(state: WidgetState, art: Artwork?) = NowPlayingLayout(state, art)
}

/**
 * Album card (like Spotify's NPV: blurred dominant-color background + large
 * cover + three buttons, 4x2 by default).
 */
class AlbumCardWidget : FlutifyGlanceWidget() {
    override val sizeMode = SizeMode.Responsive(
        setOf(DpSize(110.dp, 110.dp), DpSize(250.dp, 110.dp), DpSize(250.dp, 140.dp), DpSize(250.dp, 180.dp)),
    )

    @Composable
    override fun Content(state: WidgetState, art: Artwork?) = AlbumCardLayout(state, art)
}

/**
 * Square cover (full-bleed cover + gradient-backed text + play button, 2x2 by
 * default).
 */
class CoverWidget : FlutifyGlanceWidget() {
    override val sizeMode = SizeMode.Responsive(
        setOf(DpSize(48.dp, 48.dp), DpSize(110.dp, 110.dp), DpSize(180.dp, 180.dp)),
    )

    @Composable
    override fun Content(state: WidgetState, art: Artwork?) = CoverLayout(state, art)
}

/**
 * Up next (current track + the next few, tap to play, 4x3 by default).
 */
class UpNextWidget : FlutifyGlanceWidget() {
    override val sizeMode = SizeMode.Responsive(
        // Finer height steps: the list sizes its row count by the step
        // height, so the closer the step is to the real height, the less blank
        // space at the bottom
        listOf(110, 145, 180, 215, 250, 285, 320, 360).map { DpSize(250.dp, it.dp) }.toSet(),
    )

    @Composable
    override fun Content(state: WidgetState, art: Artwork?) = UpNextLayout(state, art)
}

class NowPlayingWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = NowPlayingWidget()
}

class AlbumCardWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = AlbumCardWidget()
}

class CoverWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = CoverWidget()
}

class UpNextWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = UpNextWidget()
}

object FlutifyWidgets {
    private val all: List<GlanceAppWidget> by lazy {
        listOf(NowPlayingWidget(), AlbumCardWidget(), CoverWidget(), UpNextWidget())
    }

    /**
     * Refreshes every instance of every style; updateAll returns right away
     * for styles that were never added.
     */
    suspend fun refreshAll(context: Context) {
        all.forEach { widget -> runCatching { widget.updateAll(context) } }
    }
}

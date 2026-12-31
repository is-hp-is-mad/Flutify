import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../core/utils/frame_stats.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../models/track.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../theme/flutify_tokens.dart';
import '../../shell/ohos/hand_reach.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/lyrics_keep_awake.dart';
import '../../widgets/menu/desktop_menu.dart';
import '../../widgets/playback_scrubber.dart';
import 'android_player_scene.dart';
import 'immersive_lyrics_screen.dart';
import 'lyrics/glass_icon_button.dart';
import 'lyrics/lyrics_backdrop.dart';
import 'lyrics/lyrics_translation_controls.dart';
import 'lyrics/lyrics_view.dart';
import 'player_destinations_sheet.dart';
import 'player_expansion.dart';
import 'player_scene_chrome.dart';
import 'queue_list.dart';
import 'super_screen_page.dart';
import 'widgets/canvas_artwork.dart';
import 'widgets/swipeable_artwork.dart';

export 'player_scene_chrome.dart' show PlayerView;

/// The player scene shared by all platforms: artwork / lyrics / queue switch
/// within one layout and set of animations.
///
/// [AndroidPlayerScene] picks the portrait (narrow window) or landscape (wide
/// window) layout based on size; the full-screen player route, the desktop
/// dialog and the desktop immersive lyrics page all use it, differing only in
/// the shell (top bar, volume, etc.).
class PlayerSceneView extends StatefulWidget {
  const PlayerSceneView({
    super.key,
    required this.track,
    this.playbackContext,
    required this.remote,
    this.expansionAnimation,
    this.initialView = PlayerView.artwork,
    this.topBar,
    this.controlsFooter,
    this.maxLandscapeWidth = 960,
    this.immersiveEntry = true,
    this.fullBackdrop = false,
    this.lyricsLineCursor,
    this.controlsOnLeft = false,
    this.titleTrailing,
    this.activity,
    this.onControlsVisibleChanged,
    this.hideFooterWhenIdle = false,
    this.expandControlsOnArtworkTap = false,
    this.miniWhenIdle = false,
    this.devicesOpen,
    this.pinned = false,
    this.onPinnedChanged,
    this.initiallyExpanded = false,
  }) : assert(topBar != null || playbackContext != null);

  final SpotifyTrack track;

  /// The playback source shown in the default top bar; can be omitted when a
  /// custom [topBar] is provided.
  final PlaybackContext? playbackContext;
  final bool remote;
  final Animation<double>? expansionAnimation;
  final PlayerView initialView;

  /// Replaces the default top bar (close, playback source, more). Its height
  /// determines the scene's top inset.
  final Widget? topBar;

  /// An extra row below the playback buttons (e.g. the desktop volume bar),
  /// aligned to the width of the progress bar.
  final Widget? controlsFooter;

  /// Maximum width of the scene content in landscape.
  final double maxLandscapeWidth;

  /// Whether the lyrics toolbar offers an "Immersive lyrics" entry (the
  /// immersive page itself doesn't need one).
  final bool immersiveEntry;

  /// Keeps the full flowing background effect in every view (the immersive page
  /// always shows lyrics).
  final bool fullBackdrop;

  /// Mouse cursor for lyric lines; the immersive page passes
  /// [MouseCursor.defer] to keep idle cursor hiding.
  final MouseCursor? lyricsLineCursor;

  /// In landscape, the control card is on the left and lyrics / artwork / queue
  /// on the right.
  final bool controlsOnLeft;

  /// Extra action next to the heart button in the title row, shown / hidden
  /// with the controls; defaults to the "Connect" device button (expands the
  /// device list in place).
  final Widget? titleTrailing;

  /// Fires when buttons the host draws outside the scene are hovered, keeping
  /// the controls visible.
  final Listenable? activity;

  /// Called when the controls are shown / hidden, so the host can hide its own
  /// floating buttons in sync.
  final ValueChanged<bool>? onControlsVisibleChanged;

  /// When idle, hides the bottom bar (device / lyrics / queue buttons) too.
  final bool hideFooterWhenIdle;

  /// In landscape, tapping the artwork in the card enlarges / restores the
  /// controls (instead of returning to the artwork view). Portrait still
  /// returns to the artwork.
  final bool expandControlsOnArtworkTap;

  /// When the controls collapse from being idle, leaves a mini bar at the
  /// bottom (artwork, title, common buttons, as on phones).
  final bool miniWhenIdle;

  /// Whether the device list (Connect) is expanded; the host (e.g. "Connect" in
  /// the top "⋯" menu) can control it through this. If omitted, the scene
  /// manages it itself.
  final ValueNotifier<bool>? devicesOpen;

  /// Pins the controls: they no longer collapse into the bottom mini bar when
  /// idle.
  final bool pinned;

  /// When non-null, the bottom bar offers a "Pin" button (pinning the card view
  /// open is supported in both portrait and landscape), called back with the
  /// new state on tap.
  final ValueChanged<bool>? onPinnedChanged;

  /// In landscape with [controlsOnLeft], start with the enlarged control card
  /// (big artwork).
  final bool initiallyExpanded;

  /// Expands / collapses the device list (refreshing the devices at the same
  /// time).
  static void toggleDevices(BuildContext context, ValueNotifier<bool> open) {
    context.read<ConnectProvider?>()?.refresh();
    open.value = !open.value;
  }

  /// Finds the player scene in [context]'s subtree and reads its current view
  /// (artwork, lyrics or queue).
  ///
  /// When the player screen changes presentation (wide-screen dialog to
  /// full-screen page), this is used to keep showing the same view.
  static PlayerView? currentViewIn(BuildContext context) {
    PlayerView? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement) {
        final state = element.state;
        if (state is _PlayerSceneViewState) {
          found = state._view;
          return;
        }
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  @override
  State<PlayerSceneView> createState() => _PlayerSceneViewState();
}

class _PlayerSceneViewState extends State<PlayerSceneView> {
  late PlayerView _view = widget.initialView;
  bool _destinationsOpen = false;
  bool _canvasPlaying = false;
  bool _hoveringArtwork = false;

  /// Control card enlargement progress (0–1): the text in the card grows along
  /// with it.
  final ValueNotifier<double> _expandN = ValueNotifier<double>(0);

  /// Whether the device list (Connect) is expanded inline at the bottom of the
  /// control card; used instead of a popup in both portrait and landscape.
  final ValueNotifier<bool> _ownDevicesOpen = ValueNotifier<bool>(false);
  ValueNotifier<bool> get _devicesOpen => widget.devicesOpen ?? _ownDevicesOpen;

  /// Actions on the mini bar use this to wake the collapsed controls.
  final ValueNotifier<int> _wake = ValueNotifier<int>(0);
  late final Listenable _sceneActivity = Listenable.merge([
    ?widget.activity,
    _wake,
  ]);

  @override
  void dispose() {
    _expandN.dispose();
    _ownDevicesOpen.dispose();
    _wake.dispose();
    super.dispose();
  }

  Object? _lyricsInputs;
  Widget? _lyricsView;

  /// Reuses the same lyrics widget instance for the same track and parameters:
  /// when the pin button, a view switch and so on rebuild this widget, Flutter
  /// sees the same instance and skips rebuilding the whole song's lyrics.
  Widget _lyrics() {
    final inputs = (widget.track, widget.remote, widget.lyricsLineCursor);
    if (_lyricsView != null && _lyricsInputs == inputs) return _lyricsView!;
    _lyricsInputs = inputs;
    return _lyricsView = LyricsKeepAwake(
      child: LyricsView(
        appleMusicStyle: true,
        key: ValueKey((widget.track.id, widget.remote)),
        track: widget.track,
        remote: widget.remote,
        bottomInset: 24,
        lineCursor: widget.lyricsLineCursor ?? SystemMouseCursors.click,
      ),
    );
  }

  Widget _scaled(Widget child, {double gain = 0.14}) =>
      PlayerSceneExpandScale(scale: _expandN, gain: gain, child: child);

  void _toggle(PlayerView view) {
    final next = _view == view ? PlayerView.artwork : view;
    FrameStats.watch('播放页切到 ${next.name}');
    setState(() => _view = next);
  }

  Future<void> _showDestinations(BuildContext context) async {
    if (_destinationsOpen) return;
    setState(() => _destinationsOpen = true);
    try {
      await PlayerDestinationsSheet.show(context, widget.track);
    } finally {
      if (mounted) setState(() => _destinationsOpen = false);
    }
  }

  /// Buttons floating over the lyrics. All carry 4 of transparent touch
  /// margin, so the visible gap between them is 8.
  Widget _lyricsActions(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final wide = window.width >= 800;
    // Same test as the desktop dialog in FullPlayerSheet: there the order
    // matches the right panel's lyrics card (translation, super lyrics,
    // immersive); phones keep translation at the card's edge.
    final desktop = wide && window.height >= 600;
    final available =
        widget.immersiveEntry && SuperScreenPage.available(context);
    final elsewhere = available && SuperScreenPage.isElsewhere(context);
    final superLyrics = available
        ? GlassIconButton(
            icon: Icons.tv_rounded,
            selected: elsewhere ? true : null,
            size: 36,
            tapSize: 36 + 2 * LyricsTranslationButton.playerTapInset,
            tooltip: elsewhere
                ? context.l10n.superScreenStop
                : context.l10n.superScreenOpen,
            onPressed: () => SuperScreenPage.open(context),
          )
        : null;
    // Translation stays at the card's edge on the left as well
    final translationFirst = desktop || HandReach.leftOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!translationFirst) ?superLyrics,
        const LyricsTranslationButton.player(),
        if (translationFirst) ?superLyrics,
        // The desktop dialog also offers an entry to immersive full-screen
        // lyrics.
        if (widget.immersiveEntry && wide)
          GlassIconButton(
            icon: Icons.open_in_full_rounded,
            size: 36,
            tapSize: 36 + 2 * LyricsTranslationButton.playerTapInset,
            tooltip: context.l10n.lyricsImmersive,
            onPressed: () => ImmersiveLyricsScreen.open(context),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final remote = widget.remote;
    final expansion = widget.expansionAnimation;
    final canvasEnabled = context.select<PreferencesProvider?, bool>(
      (p) => p?.prefs.canvasEnabled ?? true,
    );
    return GlassMenuScope(
      child: LyricsTranslationScope(
        child: AndroidPlayerScene(
          lyricsMode: _view == PlayerView.lyrics,
          queueMode: _view == PlayerView.queue,
          maxLandscapeWidth: widget.maxLandscapeWidth,
          controlsOnLeft: widget.controlsOnLeft,
          activity: _sceneActivity,
          onControlsVisibleChanged: (visible) {
            // Collapse the device list together with the controls so it doesn't
            // stretch the mini bar
            if (!visible) _devicesOpen.value = false;
            widget.onControlsVisibleChanged?.call(visible);
          },
          hideFooterWhenIdle: widget.hideFooterWhenIdle,
          expandControlsOnArtworkTap: widget.expandControlsOnArtworkTap,
          expandOut: _expandN,
          pinned: widget.pinned,
          initiallyExpanded: widget.initiallyExpanded,
          idleMini: widget.miniWhenIdle
              ? PlayerSceneMiniBar(
                  track: track,
                  remote: remote,
                  onDevices: () {
                    _devicesOpen.value = true;
                    _wake.value++;
                  },
                )
              : null,
          onArtworkTap: () => setState(() => _view = PlayerView.artwork),
          interactionSuspended: _destinationsOpen,
          background: PlayerExpansionReveal(
            animation: expansion,
            rise: 0,
            // Mini bar color → player screen artwork color: the blend spans
            // almost the whole travel
            progress: PlayerExpansionMotion.backdrop,
            child: LyricsBackdrop(
              imageUrl: track.coverUrl,
              reducedEffects:
                  !widget.fullBackdrop && _view != PlayerView.lyrics,
            ),
          ),
          // The same native texture keeps flowing across artwork/lyrics/queue.
          lyricsBackground: const SizedBox.expand(),
          topBar:
              widget.topBar ??
              PlayerExpansionReveal(
                animation: expansion,
                start: 0.04,
                rise: 0.25,
                child: PlayerSceneTopBar(
                  track: track,
                  playbackContext: widget.playbackContext!,
                  onConnect: () =>
                      PlayerSceneView.toggleDevices(context, _devicesOpen),
                ),
              ),
          titleBuilder: (context, progress) => PlayerExpansionReveal(
            animation: expansion,
            // Only enlarge the title / artist text; button tooltips keep their
            // normal size
            child: PlayerSceneTitleRow(
              track: track,
              compact: true,
              lyricsProgress: progress,
              trailing: widget.titleTrailing,
              textScale: _expandN,
              textScaleGain: 0.6,
              onTap: _view != PlayerView.artwork
                  ? () => _showDestinations(context)
                  : null,
            ),
          ),
          controlsHeightReduction: remote
              ? 0
              : PlaybackScrubber.expandedLabelHeight(context) + 8,
          footerHeightReduction: 12,
          controlsBuilder: (context, progress) => PlayerExpansionReveal(
            animation: expansion,
            opacityKey: const ValueKey('player-expansion-controls'),
            child: _scaled(
              PlayerSceneControlsGroup(
                track: track,
                glass: false,
                remote: remote,
                showTitle: false,
                lyricsProgress: progress,
                footer: widget.controlsFooter,
              ),
            ),
          ),
          footerBuilder: (context, progress) => PlayerExpansionReveal(
            animation: expansion,
            child: PlayerSceneBottomBar(
              view: _view,
              onToggle: _toggle,
              lyricsProgress: progress,
              devicesOpen: _devicesOpen,
              // The pin sits in the card's bottom bar, left of the lyrics
              // button, closest to the card it pins; in portrait it appears
              // only in the lyrics / queue views (when the card collapses
              // automatically)
              pin:
                  widget.onPinnedChanged != null &&
                      (widget.controlsOnLeft || _view != PlayerView.artwork)
                  ? PlayerScenePinButton(
                      pinned: widget.pinned,
                      onChanged: widget.onPinnedChanged!,
                    )
                  : null,
              // With the control card on the left, the translation toggle moves
              // into the bottom bar (lyrics view only) instead of floating
              // beside the lyrics
              translation: widget.controlsOnLeft && _view == PlayerView.lyrics
                  ? const LyricsTranslationToggle()
                  : null,
            ),
          ),
          artworkBuilder: (context, size, progress) => PlayerArtworkHero(
            imageUrl: track.coverUrl,
            child: ValueListenableBuilder<double>(
              valueListenable: _expandN,
              builder: (context, expandVal, _) {
                // Whether it's the big artwork inside the expanded card or the
                // artwork view after leaving lyrics / queue, the Canvas doesn't
                // autoplay; instead a play / stop Canvas button is provided in
                // the bottom-right corner of the enlarged artwork. With a mouse
                // it shows on hover; phones and tablets have no hover, so
                // there it is always shown (issue #204)
                final isEnlarged =
                    (progress == 0 && _view == PlayerView.artwork) ||
                    (widget.controlsOnLeft && expandVal > 0.5);
                final canvasActive = _canvasPlaying;
                final showCanvasButton =
                    FlutifyPlatform.isMobile || _hoveringArtwork;
                return MouseRegion(
                  onEnter: (_) {
                    if (!_hoveringArtwork) {
                      setState(() => _hoveringArtwork = true);
                    }
                  },
                  onExit: (_) {
                    if (_hoveringArtwork) {
                      setState(() => _hoveringArtwork = false);
                    }
                  },
                  child: ClipRRect(
                    borderRadius: context.tokens.radius(28 - 18 * progress),
                    child: SizedBox.square(
                      dimension: size,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          SwipeableArtwork(
                            url: track.coverUrl,
                            size: size,
                            child: canvasActive
                                ? TickerMode(
                                    // Only used to pause / resume the Canvas
                                    // video (CanvasArtwork reads it to decide
                                    // active); it must never wrap
                                    // SwipeableArtwork, or it would freeze the
                                    // swipe bounce-back and the artwork fade-in
                                    // animation
                                    enabled: isEnlarged,
                                    child: CanvasArtwork(
                                      track: track,
                                      size: size,
                                      remote: remote,
                                      borderRadius: BorderRadius.zero,
                                    ),
                                  )
                                : CoverImage(
                                    url: track.coverUrl,
                                    size: size,
                                    cacheSize: 400,
                                    filterQuality: progress == 0
                                        ? FilterQuality.high
                                        : FilterQuality.medium,
                                    borderRadius: BorderRadius.zero,
                                  ),
                          ),
                          if (isEnlarged && canvasEnabled)
                            Positioned(
                              right: 12,
                              bottom: 12,
                              child: AnimatedOpacity(
                                opacity: showCanvasButton ? 1.0 : 0.0,
                                duration: context.motion(
                                  const Duration(milliseconds: 180),
                                ),
                                child: IgnorePointer(
                                  ignoring: !showCanvasButton,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {},
                                    child: GlassIconButton(
                                      icon: _canvasPlaying
                                          ? Icons.motion_photos_pause_rounded
                                          : Icons.motion_photos_on_rounded,
                                      size: 38,
                                      selected: _canvasPlaying,
                                      tooltip: _canvasPlaying
                                          ? context.l10n.playerCanvasStop
                                          : context.l10n.playerCanvasPlay,
                                      onPressed: () => setState(
                                        () => _canvasPlaying = !_canvasPlaying,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          lyrics: _lyrics(),
          translation: widget.controlsOnLeft
              ? const SizedBox.shrink()
              // The scene aligns this box with the card; nudge it by the touch
              // ring so the *visible* chip edge lines up instead.
              : Transform.translate(
                  offset: Offset(
                    HandReach.leftOf(context)
                        ? -LyricsTranslationButton.playerTapInset
                        : LyricsTranslationButton.playerTapInset,
                    LyricsTranslationButton.playerTapInset,
                  ),
                  child: _lyricsActions(context),
                ),
          queue: const QueueList(horizontalPadding: 16),
        ),
      ),
    );
  }
}

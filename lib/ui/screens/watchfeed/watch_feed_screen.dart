import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/render/clip_safe_fill.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../models/track.dart';
import '../../../models/watch_feed.dart';
import '../../../providers/appearance_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/media_controls/media_controls_sync.dart';
import '../../../services/media_controls/system_media_controls.dart';
import '../../../services/spotify_api_service.dart';
import '../../../services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import '../../../services/watchfeed/preview_player.dart';
import '../../../theme/hyper_back_chevron.dart';
import '../../../theme/md3e_theme.dart';
import '../../../theme/system_bars.dart';
import '../../shell/shell_chrome.dart';
import '../../widgets/skeleton.dart';
import '../detail/album_detail_screen.dart';
import 'watch_feed_shortcuts.dart';
import 'widgets/feed_animations.dart';
import 'widgets/feed_item_card.dart';

/// The official vertical-swipe discovery feed (matching Spotify's watch feed /
/// discovery feed).
///
/// - Swipe up / down: browse items one by one within the same feed (the next
///   card peeks 6% from the bottom, neighboring pages at 0.8 opacity);
/// - Swipe left / right: switch between the main feed and the related feeds
///   sent by the server (`pivoting.additional_pages_uris`), with the top bar
///   title switching to the matching "#tag" and page dots shown;
/// - The sound is each item's own ~30-second preview (a separate player;
///   entering pauses the main player); only tapping the track row plays the
///   full song in the main player;
/// - Tapping a #tag opens that tag's feed (pushed, and browsing continues after
///   returning).
class WatchFeedScreen extends StatefulWidget {
  const WatchFeedScreen({
    super.key,
    required this.feedUri,
    this.title = '',
    this.player,
  });

  /// `spotify:watch-feed:…`
  final String feedUri;

  /// The title on the entry card (shown until the server's header title
  /// arrives).
  final String title;

  /// Externally injected preview player (for tests); when null this page
  /// creates one and disposes it.
  final WatchFeedPreviewPlayer? player;

  @override
  State<WatchFeedScreen> createState() => _WatchFeedScreenState();
}

class _WatchFeedScreenState extends State<WatchFeedScreen> {
  late final WatchFeedPreviewPlayer _player =
      widget.player ?? WatchFeedPreviewPlayer();
  final PageController _horizontal = PageController();
  late final AppLifecycleListener _lifecycle;

  /// Horizontal pages: main feed + related feeds.
  List<String> _feedUris = const [];

  /// Horizontal page titles (from the server header; the entry title is the
  /// fallback when missing).
  List<String> _titles = const [];

  int _hIndex = 0;

  /// Whether this page is currently covered by another page (e.g. the feed
  /// opened from a #tag): all previews pause while covered.
  bool _covered = false;

  /// The main player was playing when returning from a page on top (e.g. an
  /// album page): previews stay paused without interrupting it, until the user
  /// moves to another song in the feed (swiping up / down / left / right) or
  /// taps to resume the preview.
  bool _yieldedToMain = false;

  /// Vertical swipe hint (server-provided text; shown only once per device).
  String _verticalHint = '';
  bool _showVerticalHint = false;

  /// Horizontal swipe hint ("Swipe for more feeds", shown only once per
  /// device).
  String _associatedHint = '';
  bool _showAssociatedHint = false;
  Timer? _associatedHintTimer;
  TaskbarLyricsControls? _taskbarLyrics;

  @override
  void initState() {
    super.initState();
    _feedUris = [widget.feedUri];
    _titles = [if (widget.title.isNotEmpty) widget.title];
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _taskbarLyrics = context.read<TaskbarLyricsControls?>();
    // The overall gain applies to previews as well.
    final playback = context.read<PlaybackProvider?>();
    if (playback != null) _player.setBaseVolume(playback.volumeGainFactor);
    // This page is the player: pause main playback on entry (the official feed
    // takes over the sound too).
    WidgetsBinding.instance.addPostFrameCallback((_) => _pauseMainPlayback());
  }

  @override
  void dispose() {
    _taskbarLyrics?.clearWatchFeedOverride();
    // Withdraw the "hide bottom navigation" request; do it in a microtask to
    // avoid notifying the shell to rebuild while the tree is being unmounted.
    final chrome = ShellChrome.instance;
    final owner = this;
    scheduleMicrotask(() => chrome.request(owner, null, hide: false));
    _associatedHintTimer?.cancel();
    _lifecycle.dispose();
    _horizontal.dispose();
    if (widget.player == null) _player.dispose();
    super.dispose();
  }

  /// Whether the app is in the foreground: when it isn't, previews pause and
  /// videos are unloaded.
  bool _foreground = true;

  /// Whether a preview was playing when the app went to the background:
  /// returning to the foreground only resumes what was playing (a preview the
  /// user paused stays paused).
  bool _resumeOnForeground = false;

  void _onLifecycle(AppLifecycleState state) {
    final foreground =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (foreground == _foreground) return;
    if (!foreground) {
      _resumeOnForeground = _player.isPlaying || _player.isLoading;
      _player.pause();
    } else if (_resumeOnForeground && !_covered) {
      _resumeOnForeground = false;
      _player.resume();
    }
    setState(() => _foreground = foreground);
  }

  void _pauseMainPlayback() {
    if (!mounted) return;
    final playback = context.read<PlaybackProvider?>();
    if (playback != null && playback.isPlaying) playback.pause();
  }

  /// The first page of the main feed arrived: set up the related feeds, header
  /// titles and hints.
  void _onMainFeedLoaded(WatchFeedPage page) {
    if (!mounted) return;
    final prefs = context.read<PreferencesProvider?>();
    setState(() {
      if (page.associatedFeedUris.isNotEmpty && _feedUris.length == 1) {
        _feedUris = [widget.feedUri, ...page.associatedFeedUris];
      }
      if (page.headerTitles.isNotEmpty) _titles = page.headerTitles;
      _verticalHint = page.verticalOnboardingText;
      _associatedHint = page.associatedOnboardingText;
      _showVerticalHint =
          _verticalHint.isNotEmpty &&
          !(prefs?.watchFeedOnboardingShown ?? true);
    });
    if (_feedUris.length > 1 &&
        _associatedHint.isNotEmpty &&
        !(prefs?.watchFeedPivotHintShown ?? true)) {
      // Official behavior: slides in from the right after a 5000ms delay.
      _associatedHintTimer = Timer(const Duration(seconds: 5), () {
        if (mounted && !_covered) setState(() => _showAssociatedHint = true);
      });
    }
  }

  void _dismissVerticalHint() {
    if (!_showVerticalHint) return;
    context.read<PreferencesProvider?>()?.setWatchFeedOnboardingShown(true);
    setState(() => _showVerticalHint = false);
  }

  void _dismissAssociatedHint() {
    _associatedHintTimer?.cancel();
    if (!_showAssociatedHint) return;
    context.read<PreferencesProvider?>()?.setWatchFeedPivotHintShown(true);
    setState(() => _showAssociatedHint = false);
  }

  /// The user moved to an item or tapped to resume the preview: the feed takes
  /// the sound back and main playback pauses.
  void _onItemActivated() {
    if (_yieldedToMain) setState(() => _yieldedToMain = false);
    _pauseMainPlayback();
    _dismissVerticalHint();
  }

  Future<void> _openHashtag(WatchFeedHashtag tag) => _cover(
    WatchFeedScreen(
      feedUri: tag.navigationUri,
      title: tag.title,
      player: widget.player,
    ),
  );

  /// Pushes a page on top of this one: previews pause meanwhile. On return:
  /// - If the user started playback over there (the main player is playing):
  ///   previews stay paused without interrupting it, until the user moves to
  ///   the next track in the feed;
  /// - Otherwise this page takes the sound back (the feed is the player).
  Future<void> _cover(Widget page) async {
    await _player.pause();
    _taskbarLyrics?.clearWatchFeedOverride();
    if (!mounted) return;
    setState(() => _covered = true);
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (!mounted) return;
    final mainPlaying =
        context.read<PlaybackProvider?>()?.isPlaybackActive ?? false;
    setState(() {
      _covered = false;
      _yieldedToMain = mainPlaying;
    });
    if (!mainPlaying) _pauseMainPlayback();
  }

  /// Tapping the track row in the bottom-left corner: opens the album
  /// containing this song, scrolled to this track; when the album isn't
  /// available (the server provided no track menu component), falls back to
  /// playing the full song directly.
  void _openTrack(SpotifyTrack track, List<SpotifyTrack> queue) {
    final album = track.album;
    if (album == null || album.id.isEmpty) {
      _playFull(track, queue);
      return;
    }
    unawaited(_cover(AlbumDetailScreen(album: album, focusTrack: track)));
  }

  /// Plays the full song: stops the preview and hands over to the main player
  /// (queue = the tracks loaded in this feed).
  void _playFull(SpotifyTrack track, List<SpotifyTrack> queue) {
    _player.pause();
    context.read<PlaybackProvider?>()?.playTrack(
      track,
      contextQueue: queue,
      context: const PlaybackContext.feed(),
    );
  }

  void _stepHorizontal(int delta) {
    final target = _hIndex + delta;
    if (target < 0 || target >= _feedUris.length || !_horizontal.hasClients) {
      return;
    }
    _horizontal.animateToPage(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _stepHorizontal(-1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _stepHorizontal(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    // While this page is the current page of its tab, ask the shell to hide the
    // bottom navigation and mini player; withdraw the request when an album
    // page or similar is pushed on top, since those pages show their frame as
    // usual. ModalRoute.isCurrentOf triggers a rebuild when the route stack
    // changes.
    final isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final navigator = Navigator.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ShellChrome.instance.request(this, navigator, hide: isCurrent);
      }
    });
    final theme =
        context.watch<AppearanceProvider?>()?.theme(Brightness.dark) ??
        MD3ETheme.dark;
    return Theme(
      data: theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBarsStyle(Brightness.dark),
        child: ChangeNotifierProvider<WatchFeedPreviewPlayer>.value(
          value: _player,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Focus(
              autofocus: true,
              onKeyEvent: (_, event) => _onKey(event),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // The feed fills the whole area below the status bar, and the
                  // top bar floats over the top of the card (matching the
                  // official pivoting_host_layout).
                  Padding(
                    padding: EdgeInsets.only(
                      top: MediaQuery.paddingOf(context).top,
                    ),
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      removeBottom: true,
                      child: PageView.builder(
                        controller: _horizontal,
                        itemCount: _feedUris.length,
                        onPageChanged: (i) {
                          // Switching feeds left / right also counts as
                          // changing songs: take the sound back.
                          setState(() {
                            _hIndex = i;
                            _yieldedToMain = false;
                          });
                          _pauseMainPlayback();
                          _dismissAssociatedHint();
                        },
                        itemBuilder: (context, i) => _FeedPager(
                          key: ValueKey(_feedUris[i]),
                          feedUri: _feedUris[i],
                          active: i == _hIndex && !_covered,
                          autoplay: !_yieldedToMain,
                          foreground: _foreground,
                          player: _player,
                          onFirstPage: i == 0 ? _onMainFeedLoaded : null,
                          onItemActivated: _onItemActivated,
                          onOpenHashtag: _openHashtag,
                          onPlayFull: _openTrack,
                        ),
                      ),
                    ),
                  ),
                  _buildTopBar(context),
                  if (_showAssociatedHint) _buildAssociatedHint(context),
                  if (_showVerticalHint) _buildVerticalHint(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final l10n = context.l10n;
    final title = _hIndex < _titles.length
        ? _titles[_hIndex]
        : (_titles.isNotEmpty ? _titles.first : widget.title);
    // The top bar floats over the top of the card: put a dark-to-transparent
    // gradient underneath so the white text stays readable (it doesn't consume
    // gestures).
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x99000000), Color(0x00000000)],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 72,
            child: Column(
              children: [
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        icon: const HyperBackChevron(color: Colors.white),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          child: Text(
                            title,
                            key: ValueKey(title),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  shadows: const [
                                    Shadow(
                                      color: Colors.black54,
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                          ),
                        ),
                      ),
                      Selector<WatchFeedPreviewPlayer, bool>(
                        selector: (_, p) => p.muted,
                        builder: (context, muted, _) => IconButton(
                          key: const Key('watch-feed-mute'),
                          tooltip: muted
                              ? l10n.watchFeedUnmute
                              : l10n.watchFeedMute,
                          icon: Icon(
                            muted
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            color: Colors.white,
                          ),
                          onPressed: () => _player.setMuted(!muted),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
                if (_feedUris.length > 1)
                  _PagerDots(count: _feedUris.length, index: _hIndex),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Horizontal swipe hint: at 33% of the screen height, slides and fades in
  /// from the right (500ms), and disappears after a tap or a left / right
  /// swipe.
  Widget _buildAssociatedHint(BuildContext context) {
    return Positioned(
      right: 16,
      top: MediaQuery.sizeOf(context).height * 0.33,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 500),
        curve: kFeedEase,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(40 * (1 - t), 0),
            child: child,
          ),
        ),
        child: GestureDetector(
          onTap: _dismissAssociatedHint,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.swipe_left_rounded,
                  color: Colors.black,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  _associatedHint,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.black,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Vertical swipe hint: a 70% black scrim + a finger swipe-up animation (42%
  /// wide) + bold text; disappears on tap or after the first swipe up.
  Widget _buildVerticalHint(BuildContext context) {
    return Positioned.fill(
      child: GestureDetector(
        key: const Key('watch-feed-vertical-hint'),
        onTap: _dismissVerticalHint,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 300),
          builder: (context, t, child) => Opacity(opacity: t, child: child),
          child: ColoredBox(
            color: const Color(0xB3000000),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.42,
                    child: const FeedSwipeUpHint(),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _verticalHint,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Page dots: the selected one is a 24dp-wide white capsule, the rest are 6dp
/// dots (#33FFFFFF); with many pages only the 7 around the current one are
/// shown, and the dots at both ends shrink to 4dp (official
/// WatchFeedPagerIndicatorView).
class _PagerDots extends StatelessWidget {
  const _PagerDots({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    const window = 7;
    final start = count <= window
        ? 0
        : (index - window ~/ 2).clamp(0, count - window);
    final end = math.min(count, start + window);
    return SizedBox(
      height: 16,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = start; i < end; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index
                  ? 24
                  : ((i == start && start > 0) || (i == end - 1 && end < count))
                  ? 4
                  : 6,
              height: i == index ? 6 : 6,
              decoration: BoxDecoration(
                color: i == index ? Colors.white : const Color(0x33FFFFFF),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

/// Vertical paging for a single feed: loading / paging / loading more pages /
/// switching previews.
class _FeedPager extends StatefulWidget {
  const _FeedPager({
    super.key,
    required this.feedUri,
    required this.active,
    this.autoplay = true,
    required this.foreground,
    required this.player,
    required this.onItemActivated,
    required this.onOpenHashtag,
    required this.onPlayFull,
    this.onFirstPage,
  });

  final String feedUri;

  /// Whether this is the current horizontal page (and not covered): only the
  /// current page plays previews.
  final bool active;

  /// Whether to start the preview automatically when this becomes the current
  /// page (false when yielding to the main player).
  final bool autoplay;

  /// Whether the app is in the foreground: videos are unloaded in the
  /// background (the WebView doesn't decode in the background).
  final bool foreground;
  final WatchFeedPreviewPlayer player;
  final ValueChanged<WatchFeedPage>? onFirstPage;
  final VoidCallback onItemActivated;
  final ValueChanged<WatchFeedHashtag> onOpenHashtag;
  final void Function(SpotifyTrack track, List<SpotifyTrack> queue) onPlayFull;

  @override
  State<_FeedPager> createState() => _FeedPagerState();
}

class _FeedPagerState extends State<_FeedPager> {
  /// The next card peeks 6% from the bottom (official
  /// discovery_feed_card_peek_percent).
  static const double _peek = 0.06;

  final PageController _controller = PageController(
    viewportFraction: 1 - _peek,
  );
  final List<WatchFeedItem> _items = [];
  int _index = 0;
  bool _loading = false;
  bool _failed = false;
  bool _exhausted = false;
  Uint8List? _next;

  /// Mouse wheel cooldown (by event timestamp).
  Duration? _lastWheel;
  TaskbarLyricsControls? _taskbarLyrics;

  @override
  void initState() {
    super.initState();
    _taskbarLyrics = context.read<TaskbarLyricsControls?>();
    widget.player.addListener(_syncTaskbarLyrics);
    if (widget.active) {
      MediaControlsSync.setWatchFeedHandler(this, _onMediaControlEvent);
    }
    _loadMore();
  }

  @override
  void dispose() {
    MediaControlsSync.setWatchFeedHandler(this, null);
    widget.player.removeListener(_syncTaskbarLyrics);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _FeedPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      MediaControlsSync.setWatchFeedHandler(this, _onMediaControlEvent);
    } else if (!widget.active && oldWidget.active) {
      MediaControlsSync.setWatchFeedHandler(this, null);
    }
    // Became the current horizontal page: start playback after the first frame
    // (didUpdateWidget runs during build, and the player notifies
    // synchronously).
    if (widget.active && !oldWidget.active && widget.autoplay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playCurrent();
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _exhausted) return;
    final api = context.read<SpotifyApiService?>();
    if (api == null) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await api.watchFeed.fetchFeed(
        widget.feedUri,
        pageToken: _next,
      );
      if (!mounted) return;
      final first = _items.isEmpty;
      setState(() {
        _items.addAll(page.items);
        _next = page.nextPageToken;
        _exhausted = _next == null || page.items.isEmpty;
        _loading = false;
      });
      if (first) {
        widget.onFirstPage?.call(page);
        if (widget.autoplay) _playCurrent();
      }
    } catch (e) {
      debugPrint('[watch-feed] 加载失败：$e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// The current item of the current horizontal page: plays its preview (or
  /// stops the previous one if there is no preview).
  void _playCurrent() {
    if (!widget.active || _items.isEmpty) return;
    final item = _items[_index.clamp(0, _items.length - 1)];
    final audio = item.audio;
    if (audio == null) {
      widget.player.stop();
    } else {
      widget.player.play(audio);
    }
    _syncTaskbarLyrics();
  }

  void _syncTaskbarLyrics() {
    final taskbar = _taskbarLyrics;
    if (taskbar == null || !mounted || !widget.active || _items.isEmpty) return;
    final cur = _index.clamp(0, _items.length - 1);
    taskbar.setWatchFeedItem(
      _items[cur],
      badge: context.l10n.watchFeedBadge,
      muted: widget.player.muted,
      onPrevious: cur > 0 ? () => _step(-1) : null,
      onToggleMute: () => widget.player.setMuted(!widget.player.muted),
      onNext: cur + 1 < _items.length ? () => _step(1) : null,
    );
  }

  void _onPageChanged(int index) {
    setState(() => _index = index);
    widget.onItemActivated();
    _playCurrent();
    if (index >= _items.length - 2) _loadMore();
  }

  void _togglePlay(int index) {
    if (index != _index) return;
    final player = widget.player;
    final audio = _items[index].audio;
    if (audio == null) return;
    if (player.currentUrl == audio.url) {
      player.toggle();
    } else {
      player.play(audio);
    }
    widget.onItemActivated();
  }

  void _step(int delta) {
    final target = _index + delta;
    if (target < 0 || target >= _items.length || !_controller.hasClients) {
      return;
    }
    _controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  bool _onMediaControlEvent(MediaControlEvent event) =>
      handleWatchFeedMediaButton(
        event,
        onPrevious: () => _step(-1),
        onNext: () => _step(1),
        isMuted: () => widget.player.muted,
        setMuted: widget.player.setMuted,
      );

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final mediaResult = handleWatchFeedMediaKey(
      context,
      event,
      onPrevious: () => _step(-1),
      onNext: () => _step(1),
      onToggleMute: () => widget.player.setMuted(!widget.player.muted),
    );
    if (mediaResult == KeyEventResult.handled) return mediaResult;
    final key = event.logicalKey;
    final delta =
        key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.pageDown
        ? 1
        : key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp
        ? -1
        : 0;
    if (delta == 0) {
      if (key == LogicalKeyboardKey.keyM && event is KeyDownEvent) {
        widget.player.setMuted(!widget.player.muted);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    _step(delta);
    return KeyEventResult.handled;
  }

  /// Mouse wheel paging: a transparent layer stacked above the PageView
  /// registers first (inside the page, the Scrollable would make the subtree
  /// ignore the pointer during the paging animation, and later wheel events
  /// would leak to the PageView and leave it stuck halfway).
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      final scroll = resolved as PointerScrollEvent;
      final dy = scroll.scrollDelta.dy;
      if (dy == 0) return;
      final last = _lastWheel;
      if (last != null &&
          (scroll.timeStamp - last).abs() < const Duration(milliseconds: 450)) {
        return;
      }
      _lastWheel = scroll.timeStamp;
      _step(dy > 0 ? 1 : -1);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      if (_failed || (_exhausted && !_loading)) return _buildError(context);
      return const _FeedSkeleton();
    }
    final queue = [for (final i in _items) ?i.playableTrack];
    return Focus(
      autofocus: widget.active,
      onKeyEvent: (_, event) =>
          widget.active ? _onKey(event) : KeyEventResult.ignored,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The height is 94% of the viewport (the rest shows the next card)
          // minus an 8dp gap; on phones the width fills the screen (6dp on each
          // side), and only on wide screens (tablet / desktop) is it narrowed
          // to 9:16 and centered.
          final pageHeight = constraints.maxHeight * (1 - _peek);
          final cardHeight = pageHeight - 8;
          final cardWidth = math.min(
            constraints.maxWidth - 12,
            cardHeight * 9 / 16,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              PageView.builder(
                controller: _controller,
                scrollDirection: Axis.vertical,
                padEnds: false,
                itemCount: _items.length,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Center(
                    child: SizedBox(
                      width: cardWidth,
                      height: cardHeight,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          WatchFeedItemCard(
                            key: ValueKey(
                              _items[i].id.isNotEmpty ? _items[i].id : '$i',
                            ),
                            item: _items[i],
                            active: widget.active && i == _index,
                            foreground: widget.foreground,
                            player: widget.player,
                            onTogglePlay: () => _togglePlay(i),
                            onPlayFull: (track) =>
                                widget.onPlayFull(track, queue),
                            onOpenHashtag: widget.onOpenHashtag,
                          ),
                          _NeighborDim(controller: _controller, index: i),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Listener(
                behavior: HitTestBehavior.translucent,
                onPointerSignal: _onPointerSignal,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.wifi_off_rounded, size: 48, color: Colors.white54),
          const SizedBox(height: 16),
          Text(
            l10n.detailLoadFailed,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: Colors.white70),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () {
              setState(() => _exhausted = false);
              _loadMore();
            },
            child: Text(l10n.commonRetry),
          ),
        ],
      ),
    );
  }
}

/// Dims neighboring cards: officially the opacity is
/// `0.8 + 0.2 × (1 − |offset|)`. The background is pure black, so this equals
/// overlaying up to 20% black, which is much cheaper than an Opacity layer over
/// a whole card containing video (a platform view).
class _NeighborDim extends StatelessWidget {
  const _NeighborDim({required this.controller, required this.index});

  final PageController controller;
  final int index;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final page =
              controller.hasClients && controller.position.haveDimensions
              ? controller.page ?? 0
              : 0.0;
          final offset = (page - index).abs().clamp(0.0, 1.0);
          if (offset < 0.01) return const SizedBox.shrink();
          return DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.2 * offset),
              borderRadius: BorderRadius.circular(24),
            ),
          );
        },
      ),
    );
  }
}

/// Loading skeleton (matching the official discovery_feed_loading_layout):
/// inside a rounded card, a 48dp artwork + two text lines at the bottom left,
/// and three 24dp icon slots + one 32dp circle on the right.
class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: ColoredBox(
          color: clipSafeFill(const Color(0xFF1A1A1A)),
          child: SkeletonPulse(
            child: Stack(
              children: [
                Positioned(
                  left: 16,
                  right: 80,
                  bottom: 24,
                  child: Row(
                    children: const [
                      SkeletonBox(
                        width: 48,
                        height: 48,
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBox(width: 140, height: 14),
                            SizedBox(height: 8),
                            SkeletonBox(width: 90, height: 12),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  right: 20,
                  bottom: 24,
                  child: Column(
                    children: const [
                      SkeletonBox(width: 24, height: 24, circular: true),
                      SizedBox(height: 24),
                      SkeletonBox(width: 24, height: 24, circular: true),
                      SizedBox(height: 24),
                      SkeletonBox(width: 24, height: 24, circular: true),
                      SizedBox(height: 24),
                      SkeletonBox(width: 32, height: 32, circular: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

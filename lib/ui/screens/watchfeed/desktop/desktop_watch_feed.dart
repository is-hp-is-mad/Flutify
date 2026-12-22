import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/artist.dart';
import '../../../../models/track.dart';
import '../../../../models/watch_feed.dart';
import '../../../../providers/appearance_provider.dart';
import '../../../../providers/library_provider.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../services/media_controls/media_controls_sync.dart';
import '../../../../services/media_controls/system_media_controls.dart';
import '../../../../services/spotify_api_service.dart';
import '../../../../services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import '../../../../services/watchfeed/preview_player.dart';
import '../../../../theme/md3e_theme.dart';
import '../../../navigation/app_routes.dart';
import '../../../widgets/skeleton.dart';
import '../../../widgets/toast/app_toast.dart';
import '../watch_feed_shortcuts.dart';
import 'desktop_watch_feed_card.dart';
import 'desktop_watch_feed_left_column.dart';
import 'desktop_watch_feed_right_column.dart';
import 'desktop_watch_feed_source.dart';

/// Desktop discovery feed (matching dwp-watch-feed-view-container in the
/// Spotify desktop web player; for the captures see the "Desktop" section of
/// docs/DISCOVERY_FEED_ANALYSIS.md).
///
/// Completely different from the phone version: a modal layer covering the
/// whole window (90% black), with a 16:10 dialog in the middle split into three
/// columns: the left column has the feed title / large track title / artist /
/// album and progress / artist row and #tags; the middle column is a vertical
/// carousel of 9:16 cards (with a bit of the neighbors showing above and
/// below); the right column has mute, close, more / copy link / add to queue /
/// save, and previous / next. Main playback is paused on open and resumed on
/// close (if it was playing); leaving this layer for an album / artist page
/// closes it first.
class DesktopWatchFeed extends StatefulWidget {
  const DesktopWatchFeed({
    super.key,
    required this.feedUri,
    required this.title,
    required this.opener,
    this.initialPage,
    this.player,
  });

  /// `spotify:watch-feed:{artist|album|playlist}:<id>` (entity, Pathfinder) or
  /// `spotify:watch-feed:discovery-feed:<id>` (#tag, spclient).
  final String feedUri;
  final String title;

  /// The context of the page that opened this layer: after closing it,
  /// navigation to album / artist pages goes from here.
  final BuildContext opener;

  /// The first page already prefetched by the entry button (entity feed), to
  /// avoid a duplicate request.
  final WatchFeedEntityPage? initialPage;

  /// Injected in tests; when null, one is created and disposed here.
  final WatchFeedPreviewPlayer? player;

  /// Opens as a modal layer (on the root Navigator, a non-opaque route that
  /// dims the whole window behind it).
  static Future<void> open(
    BuildContext context, {
    required String feedUri,
    required String title,
    WatchFeedEntityPage? initialPage,
  }) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (_, _, _) => DesktopWatchFeed(
          feedUri: feedUri,
          title: title,
          opener: context,
          initialPage: initialPage,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  State<DesktopWatchFeed> createState() => _DesktopWatchFeedState();
}

class _DesktopWatchFeedState extends State<DesktopWatchFeed> {
  late final WatchFeedPreviewPlayer _player =
      widget.player ?? WatchFeedPreviewPlayer();
  late final AppLifecycleListener _lifecycle;
  final FocusNode _focus = FocusNode(debugLabel: 'desktop-watch-feed');

  late String _title = widget.title;
  late DesktopWatchFeedSource _source;
  final List<WatchFeedItem> _items = [];
  int _index = 0;
  bool _loading = false;
  bool _failed = false;

  /// Vertical carousel: viewportFraction depends on the ratio of card height to
  /// dialog height, so it is rebuilt when the size changes.
  PageController? _pager;
  double _fraction = 0;

  /// Direction of the last swipe (for the title transition): 1 down, -1 up.
  int _direction = 1;

  /// Whether the user has paged yet: before that, a bouncing white "Next"
  /// capsule is shown; afterwards it becomes a small arrow.
  bool _interacted = false;

  /// The main player was playing when this opened: resume it on close.
  bool _resumeOnClose = false;
  bool _wasPlayingBeforeHide = false;

  Duration? _lastWheel;
  PlaybackProvider? _playback;
  TaskbarLyricsControls? _taskbarLyrics;

  @override
  void initState() {
    super.initState();
    _source = _sourceFor(widget.feedUri, widget.initialPage);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _taskbarLyrics = context.read<TaskbarLyricsControls?>();
    _player.addListener(_syncTaskbarLyrics);
    MediaControlsSync.setWatchFeedHandler(this, _onMediaControlEvent);
    final playback = context.read<PlaybackProvider?>();
    _playback = playback;
    if (playback != null) {
      _resumeOnClose = playback.isPlaying;
      if (playback.isPlaying) playback.pause();
      _player.setBaseVolume(playback.volume * playback.volumeGainFactor);
      playback.addListener(_syncVolume);
    }
    _loadMore();
  }

  @override
  void dispose() {
    MediaControlsSync.setWatchFeedHandler(this, null);
    _player.removeListener(_syncTaskbarLyrics);
    _taskbarLyrics?.clearWatchFeedOverride();
    _playback?.removeListener(_syncVolume);
    _lifecycle.dispose();
    _focus.dispose();
    _pager?.dispose();
    if (widget.player == null) {
      _player.dispose();
    } else {
      _player.stop();
    }
    // After closing (including going to an album / artist page), resume the
    // main playback from before opening.
    final playback = _playback;
    if (_resumeOnClose && playback != null && !playback.isPlaying) {
      playback.togglePlayPause();
    }
    super.dispose();
  }

  DesktopWatchFeedSource _sourceFor(String uri, WatchFeedEntityPage? first) {
    final api = context.read<SpotifyApiService>();
    return uri.startsWith('spotify:watch-feed:discovery-feed')
        ? DiscoveryWatchFeedSource(api, uri)
        : EntityWatchFeedSource(api, uri, first);
  }

  void _syncVolume() {
    final playback = _playback;
    if (playback != null) {
      _player.setBaseVolume(playback.volume * playback.volumeGainFactor);
    }
  }

  void _onLifecycle(AppLifecycleState state) {
    final foreground =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (!foreground) {
      _wasPlayingBeforeHide =
          _wasPlayingBeforeHide || _player.isPlaying || _player.isLoading;
      _player.pause();
    } else if (_wasPlayingBeforeHide) {
      _wasPlayingBeforeHide = false;
      _player.resume();
    }
  }

  Future<void> _loadMore() async {
    if (_loading || !_source.hasMore) return;
    final source = _source;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final items = await source.next();
      if (!mounted || !identical(source, _source)) return;
      final first = _items.isEmpty;
      setState(() {
        _items.addAll(items);
        _loading = false;
      });
      if (first) _playCurrent();
    } catch (e) {
      debugPrint('[watch-feed] 桌面版加载失败：$e');
      if (!mounted || !identical(source, _source)) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _playCurrent() {
    if (_items.isEmpty) return;
    final audio = _items[_index].audio;
    if (audio == null) {
      _player.stop();
    } else {
      _player.play(audio);
    }
    _syncTaskbarLyrics();
  }

  void _syncTaskbarLyrics() {
    final taskbar = _taskbarLyrics;
    if (taskbar == null || !mounted || _items.isEmpty) return;
    taskbar.setWatchFeedItem(
      _items[_index],
      badge: context.l10n.watchFeedBadge,
      muted: _player.muted,
      fallbackTitle: widget.title,
      onPrevious: _index > 0 ? () => _move(-1) : null,
      onToggleMute: () => _player.setMuted(!_player.muted),
      onNext: _index + 1 < _items.length ? () => _move(1) : null,
    );
  }

  void _onPageChanged(int index) {
    if (index == _index) return;
    setState(() {
      _direction = index > _index ? 1 : -1;
      _index = index;
      _interacted = true;
    });
    _playCurrent();
    // Official behavior: preload the next page when fewer than 5 items remain.
    if (index >= _items.length - 5) _loadMore();
  }

  void _move(int delta) {
    final target = _index + delta;
    final pager = _pager;
    if (target < 0 || target >= _items.length || pager == null) return;
    if (!pager.hasClients) return;
    final instant = MediaQuery.disableAnimationsOf(context);
    if (instant) {
      pager.jumpToPage(target);
    } else {
      pager.animateToPage(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  void _close() => Navigator.of(context).maybePop();

  /// Closes this layer, then navigates (official behavior: the overlay closes
  /// whenever the path changes).
  void _navigate(void Function(BuildContext opener) go) {
    final opener = widget.opener;
    Navigator.of(context).pop();
    if (opener.mounted) go(opener);
  }

  /// Tapping a #tag: switches to that tag's feed within this layer.
  void _openHashtag(WatchFeedHashtag tag) {
    _player.stop();
    setState(() {
      _title = tag.title;
      _source = _sourceFor(tag.navigationUri, null);
      _items.clear();
      _index = 0;
      _direction = 1;
      _failed = false;
      _loading = false;
      _interacted = false;
      final old = _pager;
      _pager = null;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    });
    _loadMore();
  }

  bool _onMediaControlEvent(MediaControlEvent event) =>
      handleWatchFeedMediaButton(
        event,
        onPrevious: () => _move(-1),
        onNext: () => _move(1),
        isMuted: () => _player.muted,
        setMuted: _player.setMuted,
      );

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final mediaResult = handleWatchFeedMediaKey(
      context,
      event,
      onPrevious: () => _move(-1),
      onNext: () => _move(1),
      onToggleMute: () => _player.setMuted(!_player.muted),
    );
    if (mediaResult == KeyEventResult.handled) return mediaResult;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final item = _items.isEmpty ? null : _items[_index];
    if (key == LogicalKeyboardKey.escape) {
      _close();
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
    } else if (key == LogicalKeyboardKey.arrowLeft && item != null) {
      _toggleSave(item);
    } else if (key == LogicalKeyboardKey.arrowRight && item != null) {
      _addToQueue(item);
    } else if (key == LogicalKeyboardKey.keyM && event is KeyDownEvent) {
      _player.setMuted(!_player.muted);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Mouse wheel: one gesture pages only once (trackpad pan gestures are
  /// snapped by the PageView itself).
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
      _move(dy > 0 ? 1 : -1);
    });
  }

  void _toggleSave(WatchFeedItem item) {
    final track = item.playableTrack;
    final library = context.read<LibraryProvider?>();
    if (track == null || library == null) return;
    final wasSaved = library.isLiked(track.id);
    library.toggleLike(track);
    final l10n = context.l10n;
    AppToast.show(
      context,
      wasSaved ? l10n.toastLikeRemoved : l10n.toastLikeAdded,
      icon: wasSaved ? Icons.heart_broken_rounded : Icons.favorite_rounded,
      tone: ToastTone.success,
    );
  }

  void _addToQueue(WatchFeedItem item) {
    final track = item.playableTrack;
    if (track == null) return;
    context.read<PlaybackProvider?>()?.addToQueue(track);
    AppToast.show(
      context,
      context.l10n.toastAddedToQueue,
      icon: Icons.queue_music_rounded,
      tone: ToastTone.success,
    );
  }

  void _copyLink(WatchFeedItem item) {
    final track = item.playableTrack;
    if (track == null) return;
    Clipboard.setData(
      ClipboardData(text: 'https://open.spotify.com/track/${track.id}'),
    );
    AppToast.show(
      context,
      context.l10n.shareCopied,
      icon: Icons.link_rounded,
      tone: ToastTone.success,
    );
  }

  void _openAlbum(SpotifyTrack track) {
    final album = track.album;
    if (album == null || album.id.isEmpty) return;
    _navigate(
      (opener) => AppRoutes.openAlbum(opener, album, focusTrack: track),
    );
  }

  void _openArtist(SpotifyArtist artist) {
    if (artist.id.isEmpty) return;
    _navigate((opener) => AppRoutes.openArtist(opener, artist));
  }

  @override
  Widget build(BuildContext context) {
    final theme =
        context.watch<AppearanceProvider?>()?.theme(Brightness.dark) ??
        MD3ETheme.dark;
    return Theme(
      data: theme,
      child: ChangeNotifierProvider<WatchFeedPreviewPlayer>.value(
        value: _player,
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: Material(
            type: MaterialType.transparency,
            child: GestureDetector(
              // Tapping the dimmed area outside the dialog closes it.
              key: const Key('desktop-watch-feed-backdrop'),
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: ColoredBox(
                color: const Color(0x7A000000),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // width = min(85%, 1680, 85vh × 16/10), with a 16:10 aspect
                    // ratio.
                    final w = math.min(
                      constraints.maxWidth * 0.85,
                      math.min(1680.0, constraints.maxHeight * 0.85 * 1.6),
                    );
                    final h = w / 1.6;
                    return Center(
                      child: GestureDetector(
                        // Swallow taps inside the dialog so they don't bubble
                        // up to the dimmed area and close it.
                        onTap: () {},
                        child: SizedBox(
                          width: w,
                          height: h,
                          child: _buildDialog(context, w, h),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDialog(BuildContext context, double w, double h) {
    final size = w < 778
        ? DesktopWatchFeedSize.small
        : w < 1102
        ? DesktopWatchFeedSize.medium
        : DesktopWatchFeedSize.large;
    final item = _items.isEmpty ? null : _items[_index];
    return DesktopWatchFeedDialogBackground(
      item: item,
      width: w,
      height: h,
      child: _items.isEmpty
          ? _buildPlaceholder(context, size, w, h)
          : _buildRow(context, size, w, h, item!),
    );
  }

  /// Three-column layout (computed from the official CSS): the right column is
  /// 86/128/160 wide, and the left and middle columns each take half of the
  /// rest (16 apart); the carousel is 41% wide with 5% on each side, and cards
  /// are 9:16.
  Widget _buildRow(
    BuildContext context,
    DesktopWatchFeedSize size,
    double w,
    double h,
    WatchFeedItem item,
  ) {
    final rightW = switch (size) {
      DesktopWatchFeedSize.small => 86.0,
      DesktopWatchFeedSize.medium => 128.0,
      DesktopWatchFeedSize.large => 160.0,
    };
    final pad = switch (size) {
      DesktopWatchFeedSize.small => 16.0,
      DesktopWatchFeedSize.medium => 24.0,
      DesktopWatchFeedSize.large => 32.0,
    };
    final leftW = (w - rightW - 32) / 2;
    final carouselLeft = leftW + 16 + 32;
    final carouselW = w * 0.41;
    final cardW = w * 0.31;
    final cardH = cardW * 16 / 9;
    final fraction = ((cardH + 15) / h).clamp(0.1, 1.0);
    if (_pager == null || (fraction - _fraction).abs() > 0.004) {
      final old = _pager;
      _fraction = fraction;
      _pager = PageController(viewportFraction: fraction, initialPage: _index);
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    }
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: leftW,
          child: Padding(
            padding: EdgeInsets.all(pad),
            child: DesktopWatchFeedLeftColumn(
              title: _title,
              item: item,
              size: size,
              direction: _direction,
              player: _player,
              onOpenAlbum: _openAlbum,
              onOpenArtist: _openArtist,
              onOpenHashtag: _openHashtag,
            ),
          ),
        ),
        Positioned(
          left: carouselLeft,
          top: 0,
          bottom: 0,
          width: carouselW,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PageView.builder(
                key: ValueKey(_source),
                controller: _pager,
                scrollDirection: Axis.vertical,
                itemCount: _items.length,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, i) => Center(
                  child: SizedBox(
                    width: cardW,
                    height: cardH,
                    child: DesktopWatchFeedCard(
                      key: ValueKey(_items[i].id),
                      item: _items[i],
                      active: i == _index,
                      onTap: () => _move(i - _index),
                    ),
                  ),
                ),
              ),
              Listener(
                behavior: HitTestBehavior.translucent,
                onPointerSignal: _onPointerSignal,
              ),
            ],
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: rightW,
          child: Padding(
            padding: EdgeInsets.all(pad),
            child: DesktopWatchFeedRightColumn(
              item: item,
              size: size,
              canPrevious: _index > 0,
              canNext: _index < _items.length - 1,
              interacted: _interacted,
              onClose: _close,
              onPrevious: () => _move(-1),
              onNext: () => _move(1),
              onToggleSave: () => _toggleSave(item),
              onAddToQueue: () => _addToQueue(item),
              onCopyLink: () => _copyLink(item),
            ),
          ),
        ),
        // Official behavior: before the first page turn, "Next" is a white
        // capsule pinned to the dialog's bottom-right corner, sized to its
        // text, and not limited by the right column's width (the right column
        // can be as narrow as 54, which would squeeze out the text).
        if (!_interacted && _index < _items.length - 1)
          Positioned(
            right: pad,
            bottom: pad,
            child: DesktopWatchFeedNextPill(
              label: context.l10n.playerNext,
              large: size != DesktopWatchFeedSize.small,
              onPressed: () => _move(1),
            ),
          ),
      ],
    );
  }

  /// Loading skeleton / error state: a few shimmering text blocks in the left
  /// column and three #333 cards in the middle; the top-right close still
  /// works.
  Widget _buildPlaceholder(
    BuildContext context,
    DesktopWatchFeedSize size,
    double w,
    double h,
  ) {
    final l10n = context.l10n;
    final cardW = w * 0.31;
    final cardH = cardW * 16 / 9;
    final leftW = (w - 160 - 32) / 2;
    return Stack(
      children: [
        Positioned(
          right: 8,
          top: 8,
          child: IconButton(
            key: const Key('desktop-watch-feed-close'),
            tooltip: l10n.commonClose,
            icon: const Icon(Icons.close_rounded, color: Colors.white70),
            onPressed: _close,
          ),
        ),
        if (_failed || (!_loading && !_source.hasMore))
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.video_library_outlined,
                  size: 48,
                  color: Colors.white54,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.detailLoadFailed,
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 12),
                if (_failed)
                  TextButton(
                    onPressed: _loadMore,
                    child: Text(l10n.commonRetry),
                  ),
              ],
            ),
          )
        else
          SkeletonPulse(
            child: Stack(
              children: [
                Positioned(
                  left: 32,
                  top: 32,
                  bottom: 32,
                  width: leftW - 64,
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SkeletonBox(width: 140, height: 18),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonBox(width: 220, height: 30),
                          SizedBox(height: 12),
                          SkeletonBox(width: 160, height: 16),
                        ],
                      ),
                      SkeletonBox(width: 200, height: 32),
                    ],
                  ),
                ),
                Positioned(
                  left: leftW + 48 + w * 0.05,
                  top: (h - cardH) / 2 - 15 - cardH,
                  child: Column(
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(height: 15),
                        SkeletonBox(
                          width: cardW,
                          height: cardH,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(12),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

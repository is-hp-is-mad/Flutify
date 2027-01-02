import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/album.dart';
import '../../../models/artist.dart';
import '../../../models/image.dart';
import '../../../models/playback_context.dart';
import '../../../models/share_target.dart';
import '../../../models/track.dart';
import '../../../models/watch_feed.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../../services/watchfeed/preview_player.dart';
import '../../../theme/flutify_tokens.dart';
import '../../navigation/app_routes.dart';
import '../../screens/watchfeed/desktop/desktop_watch_feed_source.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/looping_video.dart';
import '../tv_actions.dart';
import '../tv_controls.dart';
import '../tv_screen.dart';
import 'tv_player_page.dart';

/// The discovery feed on a TV: one song at a time with its short clip. Up and
/// down on the picture go to the next one, the buttons beside it act on it.
class TvWatchFeedPage extends StatefulWidget {
  final String feedUri;
  final String title;
  final WatchFeedEntityPage? initialPage;

  const TvWatchFeedPage({
    super.key,
    required this.feedUri,
    this.title = '',
    this.initialPage,
  });

  static Future<void> open(
    BuildContext context,
    String feedUri, {
    String title = '',
    WatchFeedEntityPage? initialPage,
  }) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => TvWatchFeedPage(
        feedUri: feedUri,
        title: title,
        initialPage: initialPage,
      ),
    ),
  );

  @override
  State<TvWatchFeedPage> createState() => _TvWatchFeedPageState();
}

class _TvWatchFeedPageState extends State<TvWatchFeedPage> {
  final WatchFeedPreviewPlayer _player = WatchFeedPreviewPlayer();
  late final DesktopWatchFeedSource _source = () {
    final api = context.read<SpotifyApiService>();
    return widget.feedUri.startsWith('spotify:watch-feed:')
        ? DiscoveryWatchFeedSource(api, widget.feedUri)
        : EntityWatchFeedSource(api, widget.feedUri, widget.initialPage);
  }();
  late final AppLifecycleListener _lifecycle;
  final List<WatchFeedItem> _items = [];
  int _index = 0;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: () => unawaited(_player.pause()),
    );
    _player.setBaseVolume(context.read<PlaybackProvider>().volumeGainFactor);
    _player.addListener(_onPlayer);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The clips are heard instead
      final playback = context.read<PlaybackProvider>();
      if (playback.isPlaying) unawaited(playback.pause());
      unawaited(_load());
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _player.removeListener(_onPlayer);
    _player.dispose();
    super.dispose();
  }

  void _onPlayer() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (_loading || !_source.hasMore) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final items = await _source.next();
      if (!mounted) return;
      final first = _items.isEmpty;
      setState(() => _items.addAll(items));
      if (first) _playClip();
    } catch (e) {
      debugPrint('[watch-feed] 加载失败：$e');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _playClip() {
    if (_items.isEmpty || !(ModalRoute.isCurrentOf(context) ?? true)) return;
    final audio = _items[_index].audio;
    unawaited(audio == null ? _player.stop() : _player.play(audio));
  }

  bool _move(AxisDirection direction, {required bool held}) {
    if (axisDirectionToAxis(direction) != Axis.vertical || held) {
      return axisDirectionToAxis(direction) == Axis.vertical;
    }
    final to = _index + (direction == AxisDirection.down ? 1 : -1);
    if (to < 0 || to >= _items.length) return true;
    setState(() => _index = to);
    _playClip();
    if (to >= _items.length - 3) unawaited(_load());
    return true;
  }

  Future<void> _leaveFor(VoidCallback open) async {
    await _player.pause();
    if (mounted) open();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_items.isEmpty) {
      return TvScreen(
        child: _loading || (!_failed && _source.hasMore)
            ? const TvMessage.loading()
            : TvMessage(
                icon: Icons.smart_display_outlined,
                title: _failed
                    ? l10n.detailLoadFailed
                    : l10n.searchFilterEmptyTitle,
                buttons: [
                  TvButton(
                    icon: Icons.refresh_rounded,
                    label: l10n.commonRetry,
                    onPressed: () => unawaited(_load()),
                  ),
                ],
              ),
      );
    }
    final item = _items[_index];
    return TvScreen(
      tint: item.backgroundColor == null ? null : Color(item.backgroundColor!),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TvMetrics.side,
          vertical: TvMetrics.top,
        ),
        child: Row(
          children: [
            TvZone(
              priority: 10,
              onMove: _move,
              onOk: () => unawaited(_player.toggle()),
              builder: (context, focused) => AspectRatio(
                aspectRatio: 9 / 16,
                child: _picture(context, item, focused),
              ),
            ),
            const SizedBox(width: 44),
            Expanded(child: _about(context, item)),
          ],
        ),
      ),
    );
  }

  Widget _picture(BuildContext context, WatchFeedItem item, bool focused) {
    final visual = item.visual;
    final poster = visual.imageUrl.isNotEmpty
        ? visual.imageUrl
        : item.entityRow?.imageUrl ?? item.track?.coverUrl ?? '';
    final video =
        visual.kind == WatchFeedVisualKind.canvas &&
        !context.tokens.powerSaving;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          width: 4,
          color: focused
              ? Theme.of(context).colorScheme.inverseSurface
              : Colors.transparent,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (video)
              LoopingVideo(
                key: ValueKey(visual.videoUrl),
                videoUrl: visual.videoUrl,
                posterUrl: poster,
                playing: _player.isPlaying,
              )
            else
              CoverImage(url: poster),
            if (!_player.isPlaying && !_player.isLoading)
              const Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 44,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _about(BuildContext context, WatchFeedItem item) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final track = item.playableTrack;
    final creator = item.creator;
    final title = track?.name ?? item.entityRow?.title ?? '';
    final liked =
        track != null &&
        context.select<LibraryProvider, bool>((l) => l.isLiked(track.id));
    final following =
        creator != null &&
        context.select<LibraryProvider, bool>(
          (l) => l.isFollowing(creator.artistId),
        );
    final album = track?.album;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, color: colors.onSurfaceVariant),
            ),
          ),
        if (title.isNotEmpty) TvTitle(title, size: 30, maxLines: 2),
        if (creator != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              creator.subtitle.isEmpty
                  ? creator.name
                  : l10n.subtitleJoin(creator.name, creator.subtitle),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 19, color: colors.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 22),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: TvButtons(
            axis: Axis.vertical,
            column: 1,
            buttons: [
              if (track != null) ...[
                TvButton(
                  icon: Icons.play_arrow_rounded,
                  label: l10n.tvPlayWhole,
                  onPressed: () => _playWhole(track),
                ),
                TvButton(
                  icon: liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  label: liked ? l10n.likeRemove : l10n.likeAdd,
                  active: liked,
                  onPressed: () =>
                      context.read<LibraryProvider>().toggleLike(track),
                ),
              ],
              if (creator != null) ...[
                TvButton(
                  icon: Icons.person_rounded,
                  label: creator.name,
                  onPressed: () => unawaited(
                    _leaveFor(
                      () => AppRoutes.openArtist(context, _artist(creator)),
                    ),
                  ),
                ),
                TvButton(
                  icon: following
                      ? Icons.person_remove_rounded
                      : Icons.person_add_alt_rounded,
                  label: following ? l10n.tvUnfollow : l10n.artistFollow,
                  active: following,
                  onPressed: () => context
                      .read<LibraryProvider>()
                      .toggleFollowArtist(_artist(creator)),
                ),
              ],
              if (album != null && album.id.isNotEmpty)
                TvButton(
                  icon: Icons.album_rounded,
                  label: l10n.trackGoToAlbum,
                  onPressed: () =>
                      unawaited(_leaveFor(() => _openAlbum(album, track!))),
                ),
              // A few of them: there is only so much room
              for (final tag in item.hashtags.take(1))
                TvButton(
                  icon: Icons.tag_rounded,
                  label: tag.title,
                  onPressed: () => unawaited(
                    _leaveFor(
                      () => unawaited(
                        TvWatchFeedPage.open(
                          context,
                          tag.navigationUri,
                          title: tag.title,
                        ),
                      ),
                    ),
                  ),
                ),
              if (track != null)
                TvButton(
                  icon: Icons.more_horiz_rounded,
                  label: l10n.tvMore,
                  onPressed: () =>
                      unawaited(TvActions.trackMenu(context, track)),
                ),
              if (track == null && item.canShare && creator != null)
                TvButton(
                  icon: Icons.ios_share_rounded,
                  label: l10n.commonShare,
                  onPressed: () => unawaited(
                    showTvShare(context, ShareTarget.artist(_artist(creator))),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static SpotifyArtist _artist(WatchFeedCreator creator) => SpotifyArtist(
    id: creator.artistId,
    uri: creator.uri,
    name: creator.name,
    images: [
      if (creator.imageUrl.isNotEmpty) SpotifyImage(url: creator.imageUrl),
    ],
  );

  void _openAlbum(SpotifyAlbum album, SpotifyTrack track) =>
      AppRoutes.openAlbum(context, album, focusTrack: track);

  void _playWhole(SpotifyTrack track) {
    unawaited(_player.pause());
    unawaited(
      context.read<PlaybackProvider>().playTrack(
        track,
        contextQueue: [for (final i in _items) ?i.playableTrack],
        context: const PlaybackContext.feed(),
      ),
    );
    TvPlayerPage.open(context);
  }
}

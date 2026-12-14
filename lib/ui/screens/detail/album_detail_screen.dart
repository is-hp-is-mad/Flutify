import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:provider/provider.dart';

import '../../../core/utils/artwork_palette.dart';
import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/album.dart';
import '../../../models/playback_context.dart';
import '../../../models/share_target.dart';
import '../../../models/track.dart';
import '../../../providers/appearance_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../../theme/album_artwork_scheme.dart';
import '../../navigation/app_routes.dart';
import '../../shell/shell_chrome.dart';
import '../../widgets/content_bottom_spacer.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/expressive_card.dart';
import '../../widgets/share/share_button.dart';
import '../../widgets/track_menu.dart';
import '../../widgets/track_swipe_actions.dart';
import '../../widgets/track_tile.dart';
import '../watchfeed/widgets/watch_feed_entity_button.dart';
import 'widgets/collection_hero.dart';
import 'widgets/collection_widgets.dart';

/// Album detail page: track list, save, release info, and `More by <artist>`.
///
/// The page background comes from the cover. With increased contrast, no
/// cover, or failed color extraction, it falls back to the theme background.
class AlbumDetailScreen extends StatefulWidget {
  final SpotifyAlbum album;

  /// Track to focus on entry (scroll to that row and briefly highlight it);
  /// when null, stays at the top.
  final SpotifyTrack? focusTrack;

  const AlbumDetailScreen({super.key, required this.album, this.focusTrack});

  @override
  State<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends State<AlbumDetailScreen> {
  late Future<List<SpotifyTrack>> _tracksFuture;
  late Future<List<SpotifyAlbum>> _moreByArtistFuture;
  Color? _dominant;

  /// The album being shown: entries from the discovery feed and similar only
  /// carry id / name / cover, and it is replaced once filled in.
  late SpotifyAlbum _album = widget.album;

  /// Key of the focused track's row; focusing happens only once.
  final GlobalKey _focusKey = GlobalKey();
  bool _focusDone = false;

  /// Highlight after focusing: shown for a while, then fades out.
  bool _focusHighlight = false;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _resolveCover();
    if (_album.artists.isEmpty || _album.releaseDate.isEmpty) {
      unawaited(_fillAlbum());
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(AlbumDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.album.id != widget.album.id) {
      _album = widget.album;
      _load();
    }
    if (oldWidget.album.coverUrl != widget.album.coverUrl) _resolveCover();
  }

  /// The raw color is extracted only once per cover; the dark and light
  /// backgrounds are generated separately by [AlbumArtworkScheme].
  /// Stays null before completion, on failure, or with no cover; the page
  /// uses the theme background meanwhile.
  void _resolveCover() {
    final url = widget.album.coverUrl;
    final cached = url.isEmpty ? null : ArtworkPalette.cachedDominant(url);
    _dominant = cached;
    if (cached != null || url.isEmpty) return;
    ArtworkPalette.resolveDominant(url).then((color) {
      if (!mounted || widget.album.coverUrl != url || color == _dominant) {
        return;
      }
      setState(() => _dominant = color);
    });
  }

  /// When tracks and "More by" fail, the data layer returns empty lists; call
  /// this after sign-in to reload.
  void _load() {
    final api = context.read<SpotifyApiService>();
    _tracksFuture = api.getAlbumTracks(_album);
    _loadMoreBy(api);
  }

  void _loadMoreBy(SpotifyApiService api) {
    final album = _album;
    _moreByArtistFuture = album.artists.isEmpty
        ? Future.value(const [])
        : api
              .getArtistAlbums(album.artists.first.id)
              .then((albums) => albums.where((a) => a.id != album.id).toList());
  }

  /// Fills in album info (artists, release date, type); keeps it as is on
  /// failure. The track list is not reloaded, to avoid the focus jumping.
  Future<void> _fillAlbum() async {
    final api = context.read<SpotifyApiService>();
    try {
      final full = await api.getAlbum(widget.album.id);
      if (!mounted || full.id != widget.album.id) return;
      setState(() {
        _album = full.images.isNotEmpty
            ? full
            : SpotifyAlbum(
                id: full.id,
                name: full.name,
                uri: full.uri,
                albumType: full.albumType,
                releaseDate: full.releaseDate,
                totalTracks: full.totalTracks,
                images: widget.album.images,
                artists: full.artists,
              );
        _loadMoreBy(api);
      });
    } catch (_) {}
  }

  /// Index of the focused track in the list: by id first, then by title (the
  /// id may differ when a region substitutes the track).
  int _focusIndex(List<SpotifyTrack> tracks) {
    final focus = widget.focusTrack;
    if (focus == null) return -1;
    final byId = tracks.indexWhere((t) => t.id == focus.id);
    if (byId >= 0) return byId;
    final name = focus.name.trim().toLowerCase();
    if (name.isEmpty) return -1;
    return tracks.indexWhere((t) => t.name.trim().toLowerCase() == name);
  }

  /// On the frame after tracks load: scrolls to the focused row (placed about
  /// a third of the way down the viewport) and highlights it.
  void _scheduleFocus() {
    if (_focusDone) return;
    _focusDone = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final target = _focusKey.currentContext;
      if (!mounted || target == null) return;
      setState(() => _focusHighlight = true);
      await Scrollable.ensureVisible(
        target,
        alignment: 0.35,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
      _highlightTimer = Timer(const Duration(milliseconds: 1800), () {
        if (mounted) setState(() => _focusHighlight = false);
      });
    });
  }

  void _reload() => setState(_load);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final album = _album;
    final isSaved = context.select<LibraryProvider, bool>(
      (l) => l.isAlbumSaved(album.id),
    );
    final increaseContrast = context.select<AppearanceProvider?, bool>(
      (p) => p?.settings.increaseContrast ?? false,
    );
    final base = Theme.of(context);
    final artwork = increaseContrast || _dominant == null
        ? null
        : AlbumArtworkScheme.from(_dominant!);
    final page = artwork?.forBrightness(base.brightness);
    final playbackContext = PlaybackContext.album(
      album.name,
      uri: album.contextUri,
    );
    final mainArtist = album.artists.isNotEmpty ? album.artists.first : null;
    final resolvedArtist = mainArtist;

    return ShellBackdrop(
      color: page,
      child: Scaffold(
        backgroundColor: page,
        body: Theme(
          data: artwork == null
              ? base
              : _albumPageTheme(
                  base,
                  page!,
                  artwork.foregroundFor(base.brightness),
                ),
          child: FutureBuilder<List<SpotifyTrack>>(
            future: _tracksFuture,
            builder: (context, snapshot) {
              final theme = Theme.of(context);
              final colorScheme = theme.colorScheme;
              final tracks = snapshot.data ?? const <SpotifyTrack>[];
              final loading = snapshot.connectionState != ConnectionState.done;
              final focusIndex = loading ? -1 : _focusIndex(tracks);
              if (focusIndex >= 0) _scheduleFocus();
              final totalMs = tracks.fold<int>(
                0,
                (sum, t) => sum + t.durationMs,
              );

              // Year · 12 songs, 45 min (count and duration only appear once
              // the tracks have loaded)
              final facts = [
                if (album.releaseYear.isNotEmpty) album.releaseYear,
                if (tracks.isNotEmpty)
                  l10n.countAndDuration(
                    l10n.songCount(tracks.length),
                    Formatters.formatLongDuration(l10n, totalMs),
                  ),
              ];

              return CustomScrollView(
                // When focusing, build the whole track list (albums are
                // usually short) so the target row has a context to scroll
                // to.
                scrollCacheExtent: widget.focusTrack != null
                    ? const ScrollCacheExtent.pixels(20000)
                    : null,
                slivers: [
                  CollectionHero(
                    typeLabel: l10n.albumType(album),
                    title: album.name,
                    imageUrl: album.coverUrl,
                    meta: Row(
                      children: [
                        if (resolvedArtist != null)
                          Flexible(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(20),
                              mouseCursor: SystemMouseCursors.click,
                              onTap: () =>
                                  AppRoutes.openArtist(context, resolvedArtist),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CoverImage(
                                    url: resolvedArtist.avatarUrl,
                                    size: 24,
                                    circular: true,
                                    placeholderIcon: Icons.person_rounded,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      album.artistNames,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (facts.isNotEmpty)
                          Flexible(
                            child: Text(
                              ' · ${facts.join(' · ')}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                    collapsedAction: ContextPlayButton(
                      tracks: tracks,
                      playbackContext: playbackContext,
                      size: 44,
                      elevated: false,
                    ),
                    pageColor: page,
                  ),

                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                      child: CollectionActionRow(
                        tracks: tracks,
                        playbackContext: playbackContext,
                        afterPlay: WatchFeedEntityButton(
                          feedUri: 'spotify:watch-feed:album:${album.id}',
                          name: album.name,
                        ),
                        leading: [
                          SaveToggleButton(
                            saved: isSaved,
                            onPressed: () => context
                                .read<LibraryProvider>()
                                .toggleAlbumSaved(album),
                          ),
                          ShareButton(target: ShareTarget.album(album)),
                        ],
                      ),
                    ),
                  ),

                  if (loading)
                    const CollectionPlaceholder(loading: true)
                  else if (tracks.isEmpty &&
                      !context.read<SpotifyApiService>().isConfigured)
                    CollectionErrorPlaceholder(
                      signedOut: true,
                      onRetry: _reload,
                    )
                  else if (tracks.isEmpty)
                    CollectionPlaceholder(message: l10n.albumNoTracks)
                  else
                    SliverList(
                      delegate: SliverChildBuilderDelegate((context, index) {
                        // The album page's track menu does not include "Go to
                        // album / artist"
                        final tile = TrackMenuScope(
                          hideNavigation: true,
                          child: TrackSwipeGestures(
                            track: tracks[index],
                            child: TrackTile(
                              key: ValueKey(tracks[index].id),
                              track: tracks[index],
                              index: index + 1,
                              showCover: false,
                              showLike: false,
                              showDuration: false,
                              showDivider: true,
                              titleMaxLines: 3,
                              contextQueue: tracks,
                              playbackContext: playbackContext,
                            ),
                          ),
                        );
                        if (index != focusIndex) return tile;
                        // Focused row: the theme-colored background lights up
                        // first, then fades out after about 2 seconds.
                        return AnimatedContainer(
                          key: _focusKey,
                          duration: const Duration(milliseconds: 600),
                          curve: Curves.easeOut,
                          color: colorScheme.primary.withValues(
                            alpha: _focusHighlight ? 0.18 : 0,
                          ),
                          child: tile,
                        );
                      }, childCount: tracks.length),
                    ),

                  // Release info
                  if (!loading && tracks.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Text(
                          [
                            if (album.releaseDate.isNotEmpty)
                              Formatters.formatReleaseDate(
                                l10n,
                                album.releaseDate,
                              ),
                            l10n.countAndDuration(
                              l10n.songCount(tracks.length),
                              Formatters.formatLongDuration(l10n, totalMs),
                            ),
                          ].join('\n'),
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ),

                  // More by artist
                  SliverToBoxAdapter(
                    child: FutureBuilder<List<SpotifyAlbum>>(
                      future: _moreByArtistFuture,
                      builder: (context, snap) {
                        final more = snap.data ?? const <SpotifyAlbum>[];
                        if (more.isEmpty || mainArtist == null) {
                          return const SizedBox.shrink();
                        }
                        final section = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                              child: Text(
                                l10n.albumMoreBy(mainArtist.name),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            SizedBox(
                              height: 220,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16.0,
                                ),
                                itemCount: more.length,
                                itemBuilder: (context, i) => ExpressiveCard(
                                  title: more[i].name,
                                  subtitle: l10n.subtitleJoin(
                                    more[i].releaseYear,
                                    l10n.albumType(more[i]),
                                  ),
                                  imageUrl: more[i].coverUrl,
                                  onTap: () =>
                                      AppRoutes.openAlbum(context, more[i]),
                                ),
                              ),
                            ),
                          ],
                        );
                        if (artwork == null) return section;
                        return ColoredBox(
                          color: artwork.sectionBackground(page!),
                          child: SizedBox(
                            width: double.infinity,
                            child: section,
                          ),
                        );
                      },
                    ),
                  ),

                  const ContentBottomSpacer(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Local theme for the album page: background and foreground follow the
/// cover, so track rows need no individual recoloring.
ThemeData _albumPageTheme(ThemeData theme, Color page, Color foreground) {
  return theme.copyWith(
    scaffoldBackgroundColor: page,
    colorScheme: theme.colorScheme.copyWith(
      surface: page,
      onSurface: foreground,
      onSurfaceVariant: foreground.withValues(alpha: 0.72),
    ),
    iconTheme: theme.iconTheme.copyWith(color: foreground),
    textTheme: theme.textTheme.apply(
      bodyColor: foreground,
      displayColor: foreground,
    ),
  );
}

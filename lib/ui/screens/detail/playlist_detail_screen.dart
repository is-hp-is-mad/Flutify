import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:provider/provider.dart';

import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../models/playlist.dart';
import '../../../models/share_target.dart';
import '../../../models/track.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/backup/playlist_backup_service.dart';
import '../../../services/spotify_api_service.dart';
import '../../../theme/flutify_tokens.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/app_button.dart';
import '../../widgets/content_bottom_spacer.dart';
import '../../widgets/menu/desktop_menu.dart';
import '../../widgets/menu/mobile_menu.dart';
import '../../widgets/share/share_button.dart';
import '../../widgets/sliver_clip.dart';
import '../../widgets/toast/app_toast.dart';
import '../../widgets/track_swipe_actions.dart';
import '../../widgets/track_table/track_list_toolbar.dart';
import '../../widgets/track_table/track_sort.dart';
import '../../widgets/track_table/track_table_columns.dart';
import '../../widgets/track_table/track_table_header.dart';
import '../../widgets/track_tile.dart';
import '../watchfeed/widgets/watch_feed_entity_button.dart';
import 'widgets/collection_hero.dart';
import 'widgets/collection_widgets.dart';

/// Playlist detail page (including Liked Songs and user-created playlists).
///
/// - Library playlists reflect added / removed tracks live via select.
/// - Playlists from the Browse API usually carry no tracks, so
///   /playlists/{id} is requested on open.
class PlaylistDetailScreen extends StatefulWidget {
  final SpotifyPlaylist playlist;
  final bool initialSelecting;

  /// Radio playlist opened via "Go to song radio" / "Go to artist radio":
  /// the name of the seed track or artist.
  /// Playback records the source as radio (top bar "Playing radio · seed
  /// name").
  final String? radioSeedName;

  const PlaylistDetailScreen({
    super.key,
    required this.playlist,
    this.initialSelecting = false,
    this.radioSeedName,
  });

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  SpotifyPlaylist? _fetched;
  bool _loading = false;
  bool _loadingMore = false;

  /// Completes when this fetch ends (finished or errored); null when not
  /// fetching.
  Future<void>? _loadDone;

  /// Refreshing the playlist from the server (what is shown first may be an
  /// old snapshot cached on this device, or only the first few batches).
  bool _refreshing = false;

  /// The last refresh failed: later playback uses the cache / tracks at
  /// hand, with a short notice.
  bool _refreshFailed = false;

  /// Play was tapped and is waiting for the refresh to finish (play button
  /// spinning); [_playRequest] lets a later tap supersede an earlier one.
  bool _playPending = false;
  int _playRequest = 0;
  StreamSubscription<SpotifyPlaylist>? _playlistSub;
  Object? _error;
  late bool _selecting = widget.initialSelecting;
  final Set<String> _selectedTrackIds = {};

  /// In-playlist search only applies to this page; sorting is remembered per
  /// playlist in the `playlistTrackSorts` preference and reused the next
  /// time the same playlist opens.
  String _query = '';

  /// Whether the search box is expanded (in narrow layouts the input takes
  /// its own row, see CollectionActionRow.trailingExpanded).
  bool _searchOpen = false;

  /// Without a PreferencesProvider (some tests), sorting is only remembered
  /// in this page's memory.
  TrackSort? _unsavedSort;

  // Sorted result cache: library notifications (likes, etc.) rebuild this
  // page, so long playlists need not be re-sorted every time
  List<SpotifyTrack>? _sortedFrom;
  TrackSort? _sortedBy;
  List<SpotifyTrack> _sorted = const [];

  List<SpotifyTrack> _sortedTracks(List<SpotifyTrack> tracks, TrackSort sort) {
    if (!identical(tracks, _sortedFrom) || sort != _sortedBy) {
      _sortedFrom = tracks;
      _sortedBy = sort;
      _sorted = sort.apply(tracks);
    }
    return _sorted;
  }

  @override
  void initState() {
    super.initState();
    final p = widget.playlist;
    if (widget.initialSelecting) {
      _selectedTrackIds.addAll(
        p.tracks.map((t) => t.id).where((id) => id.isNotEmpty),
      );
    }
    final isLibraryOwned =
        p.id == LibraryProvider.likedSongsId ||
        p.id.startsWith(BackupAccount.backupLikedPrefix) ||
        context.read<LibraryProvider>().isOwnPlaylist(p.id);
    // Playlists that really exist on Spotify are always refetched with the
    // server as the source of truth: tracks stored when saving locally /
    // importing a backup are just a snapshot, and official editorial
    // playlists change every week. Playing from a snapshot would hand the
    // old order to the queue, which would not match the order the Connect
    // server expands from the current playlist, leaving only the two tracks
    // the server sends in the queue. The snapshot is shown while fetching
    // and kept if the fetch fails.
    if (!isLibraryOwned) {
      final hasSnapshot =
          p.tracks.isNotEmpty ||
          (context
                  .read<LibraryProvider>()
                  .findPlaylist(p.id)
                  ?.tracks
                  .isNotEmpty ??
              false);
      _fetch(quiet: hasSnapshot);
    }
  }

  /// What to show until (or instead of) the server's answer: the library's
  /// entry, unless only the opened one brought tracks. The library lists the
  /// account's playlists without tracks, and one opened from the backup has
  /// them even when Spotify no longer does.
  SpotifyPlaylist _snapshotOf(SpotifyPlaylist? inLibrary) =>
      inLibrary == null ||
          (inLibrary.tracks.isEmpty && widget.playlist.tracks.isNotEmpty)
      ? widget.playlist
      : inLibrary;

  /// Lazy / streaming playlist fetch: the first batch of 100 tracks renders
  /// as soon as it arrives, and the rest fill in incrementally in the
  /// background.
  /// [quiet]: a local snapshot is available to show, so refresh in the
  /// background without the loading placeholder.
  Future<void> _fetch({bool quiet = false}) async {
    await _playlistSub?.cancel();
    if (!mounted) return;
    setState(() {
      _loading = !quiet;
      _loadingMore = false;
      _error = null;
      _refreshing = true;
      _refreshFailed = false;
    });
    final completer = Completer<void>();
    _loadDone = completer.future;
    _playlistSub = context
        .read<SpotifyApiService>()
        .watchPlaylist(widget.playlist.id)
        .listen(
          (snap) {
            if (!mounted) return;
            setState(() {
              _fetched = snap;
              _loading = false;
              _loadingMore =
                  snap.totalTracks > 0 && snap.tracks.length < snap.totalTracks;
            });
          },
          onError: (Object e) {
            if (mounted) {
              setState(() {
                // With a local snapshot (e.g. a backed-up playlist the owner
                // has since made private), keep showing the snapshot rather
                // than treating it as an error
                final snapshot = _snapshotOf(
                  context.read<LibraryProvider>().findPlaylist(
                    widget.playlist.id,
                  ),
                );
                if (_fetched == null && snapshot.tracks.isEmpty) _error = e;
                _loading = false;
                _loadingMore = false;
                _refreshing = false;
                _refreshFailed = true;
              });
            }
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            if (mounted) {
              setState(() {
                _loading = false;
                _loadingMore = false;
                _refreshing = false;
              });
            }
            if (!completer.isCompleted) completer.complete();
          },
        );
    return completer.future;
  }

  @override
  void dispose() {
    _playlistSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = context.read<LibraryProvider>();

    final libraryVersion = context.select<LibraryProvider, SpotifyPlaylist?>(
      (l) => l.findPlaylist(widget.playlist.id),
    );
    final isSaved = context.select<LibraryProvider, bool>(
      (l) => l.isPlaylistSaved(widget.playlist.id),
    );
    final savedSort = context.select<PreferencesProvider?, String?>(
      (p) => p?.prefs.playlistTrackSorts[widget.playlist.id],
    );

    final playlist = _fetched ?? _snapshotOf(libraryVersion);
    final tracks = playlist.tracks;
    final isLikedSongs = playlist.id == LibraryProvider.likedSongsId;
    final isBackupLikedSongs = playlist.id.startsWith(
      BackupAccount.backupLikedPrefix,
    );
    final backupService = context.watch<PlaylistBackupService?>();
    final isExternalBackupLikedSongs =
        isBackupLikedSongs &&
        (backupService?.isExternalBackupLikedPlaylist(playlist.id) ?? true);
    final isOwn = library.isOwnPlaylist(playlist.id);
    final l10n = context.l10n;
    // "Liked Songs" is generated by LibraryProvider; its name and
    // description follow the UI language
    final title = isLikedSongs ? l10n.likedSongs : playlist.name;
    final description = isLikedSongs
        ? l10n.likedSongsDescription
        : playlist.description;
    // The song count uses the playlist total (the paged API gives
    // totalTracks on the first page), not the number loaded: while a long
    // playlist pages in, "300 loaded" no longer shows as "300 songs".
    // Dynamic playlists and the like may report 0 or too few, so take the
    // larger of the two.
    final loadedCount = tracks.length;
    final totalCount = playlist.totalTracks > loadedCount
        ? playlist.totalTracks
        : loadedCount;
    final songs = l10n.songCount(totalCount);
    final String summary;
    if (loadedCount < totalCount) {
      // Not fully loaded (still loading or failed midway): "1200 songs · 300
      // loaded"; the duration only covers the loaded part, so it is not
      // shown
      summary = '$songs · ${l10n.songCountLoaded(loadedCount)}';
    } else {
      // "12 songs, 45 min 12 sec"; only the song count when the duration is
      // unknown
      final totalMs = tracks.fold<int>(0, (sum, t) => sum + t.durationMs);
      summary = totalMs > 0
          ? l10n.countAndDuration(
              songs,
              Formatters.formatLongDuration(l10n, totalMs),
            )
          : songs;
    }

    // Play in sorted order (matching the official app); search only affects
    // the display.
    // If the saved sort is "date added" but this playlist has no added times
    // (auto-generated playlists / tracks not fetched yet): show in custom
    // order without changing the saved setting.
    final hasAddedAt = tracks.any((t) => t.addedAt != null);
    final sort = (_unsavedSort ?? TrackSort.decode(savedSort)).availableFor(
      tracks,
    );
    final sorted = _sortedTracks(tracks, sort);
    final visible = TrackSort.filter(sorted, _query);
    // Mark it when sorted: Connect playback then sends the whole list, so
    // the remote device plays in the user's order (see
    // ConnectPlayRequest.from)
    final playbackContext = _contextFor(
      playlist,
      title: title,
      isLikedSongs: isLikedSongs,
      sort: sort,
      radioSeedName: widget.radioSeedName,
      tracks: tracks,
    );
    // While the playlist is still refreshing (what is shown first is an old
    // snapshot cached on this device, or only the first few batches), do not
    // play from the list at hand: tapping play waits for the refresh to
    // finish, then plays the latest complete playlist in sorted order (see
    // _playWhenLoaded).
    // "Liked Songs" follows the library refresh and waits for the library
    // to finish loading.
    final likedRefreshing = context.select<LibraryProvider, bool>(
      (l) => isLikedSongs && l.isLoading,
    );
    final waitForRefresh = _refreshing || likedRefreshing || _playPending;
    final desktop = ShellBreakpoints.isDesktop(
      MediaQuery.sizeOf(context).width,
    );
    final compact = context.select<PreferencesProvider?, bool>(
      (p) => p?.prefs.compactTrackList ?? false,
    );

    return Scaffold(
      body: LayoutBuilder(
        // Table columns collapse with the content area width (recomputed only
        // when the window size changes)
        builder: (context, box) => _buildBody(
          context,
          playlist: playlist,
          tracks: tracks,
          sorted: sorted,
          visible: visible,
          sort: sort,
          title: title,
          description: description,
          summary: summary,
          isLikedSongs: isLikedSongs,
          isBackupLikedSongs: isBackupLikedSongs,
          isExternalBackupLikedSongs: isExternalBackupLikedSongs,
          isOwn: isOwn,
          isSaved: isSaved,
          playbackContext: playbackContext,
          waitForRefresh: waitForRefresh,
          hasAddedAt: hasAddedAt,
          compact: desktop && compact,
          columns: desktop
              ? TrackTableColumns.forWidth(
                  box.maxWidth,
                  compact: compact,
                  hasAddedAt: hasAddedAt,
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required SpotifyPlaylist playlist,
    required List<SpotifyTrack> tracks,
    required List<SpotifyTrack> sorted,
    required List<SpotifyTrack> visible,
    required TrackSort sort,
    required String title,
    required String description,
    required String summary,
    required bool isLikedSongs,
    required bool isBackupLikedSongs,
    required bool isExternalBackupLikedSongs,
    required bool isOwn,
    required bool isSaved,
    required PlaybackContext playbackContext,
    required bool waitForRefresh,
    required bool hasAddedAt,
    required bool compact,
    required TrackTableColumns? columns,
  }) {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    return CollectionTintScope(
      imageUrl: (isLikedSongs || isBackupLikedSongs) ? '' : playlist.coverUrl,
      fallback: (isLikedSongs || isBackupLikedSongs)
          ? kLikedSongsTint
          : const Color(0xFF3A3A48),
      child: CustomScrollView(
        slivers: [
          CollectionHero(
            typeLabel: l10n.typePlaylist,
            title: title,
            imageUrl: playlist.coverUrl,
            coverOverride: (isLikedSongs || isBackupLikedSongs)
                ? const _LikedSongsCover()
                : null,
            meta: _PlaylistMeta(
              description: description,
              ownerName: playlist.ownerName,
              summary: summary,
            ),
            collapsedAction: ContextPlayButton(
              tracks: sorted,
              playbackContext: playbackContext,
              size: 44,
              elevated: false,
              onPlay: waitForRefresh ? _playWhenLoaded : null,
              loading: _playPending,
            ),
          ),

          SliverToBoxAdapter(
            child: CollectionHeroFade(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: CollectionActionRow(
                  tracks: sorted,
                  playbackContext: playbackContext,
                  onPlay: waitForRefresh ? _playWhenLoaded : null,
                  playLoading: _playPending,
                  trailingExpanded: _searchOpen || _query.isNotEmpty,
                  // Only official playlists (not "Liked" or user-created) can
                  // have a video feed; the button hides itself when there is
                  // no content.
                  afterPlay: isLikedSongs || isBackupLikedSongs || isOwn
                      ? null
                      : WatchFeedEntityButton(
                          feedUri: 'spotify:watch-feed:playlist:${playlist.id}',
                          name: playlist.name,
                        ),
                  trailing: tracks.isEmpty
                      ? null
                      : TrackListToolbar(
                          query: _query,
                          onQueryChanged: (q) => setState(() => _query = q),
                          sort: sort,
                          onSortChanged: _setSort,
                          hasAddedAt: hasAddedAt,
                          compact: compact,
                          onCompactChanged: columns == null
                              ? null
                              : _setCompact,
                          onSearchOpenChanged: (open) =>
                              setState(() => _searchOpen = open),
                        ),
                  leading: [
                    if (!isLikedSongs && !isBackupLikedSongs && !isOwn)
                      SaveToggleButton(
                        saved: isSaved,
                        onPressed: () => library.togglePlaylistSaved(playlist),
                      ),
                    if (!isLikedSongs && tracks.isNotEmpty)
                      IconButton(
                        icon: Icon(
                          _selecting
                              ? Icons.check_box_rounded
                              : Icons.playlist_add_check_rounded,
                          size: 26,
                          color: _selecting
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        tooltip: _selecting
                            ? l10n.backupExitMultiSelect
                            : (isExternalBackupLikedSongs
                                  ? l10n.backupPickTracksImport
                                  : l10n.backupPickTracks),
                        onPressed: () {
                          setState(() {
                            _selecting = !_selecting;
                            if (_selecting && _selectedTrackIds.isEmpty) {
                              _selectedTrackIds.addAll(
                                visible
                                    .map((t) => t.id)
                                    .where((id) => id.isNotEmpty),
                              );
                            }
                          });
                        },
                      ),
                    if (!isBackupLikedSongs)
                      ShareButton(target: ShareTarget.playlist(playlist)),
                    if (isOwn)
                      FlutifyPopupMenuButton<String>(
                        icon: const Icon(Icons.more_horiz_rounded, size: 28),
                        tooltip: l10n.commonMoreOptions,
                        morph: true,
                        onSelected: (value) {
                          if (value == 'delete') {
                            library.deletePlaylist(playlist.id);
                            Navigator.pop(context);
                          }
                        },
                        itemBuilder: (context) => [
                          // The morphing menu on phones uses Apple-style menu
                          // rows (delete in red); desktop is unchanged
                          if (ShellBreakpoints.isDesktop(
                            MediaQuery.sizeOf(context).width,
                          ))
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(l10n.playlistDelete),
                            )
                          else
                            MobileMenu.item(
                              'delete',
                              Icons.delete_outline_rounded,
                              l10n.playlistDelete,
                              destructive: true,
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),

          if (_selecting && tracks.isNotEmpty)
            SliverToBoxAdapter(
              child: _buildSelectionBar(
                context,
                playlist: playlist,
                visible: visible,
                isExternalBackupLikedSongs: isExternalBackupLikedSongs,
              ),
            ),

          if (_loading)
            const CollectionPlaceholder(loading: true)
          else if (_error != null)
            CollectionErrorPlaceholder(
              signedOut: identical(_error, SpotifyDataException.notSignedIn),
              onRetry: _fetch,
            )
          else if (tracks.isEmpty)
            CollectionPlaceholder(
              message: isLikedSongs
                  ? l10n.playlistLikedEmpty
                  : isOwn
                  ? l10n.playlistOwnEmpty
                  : l10n.playlistEmpty,
              icon: isLikedSongs
                  ? Icons.favorite_border_rounded
                  : Icons.queue_music_rounded,
            )
          else ...[
            if (_loadingMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    value: playlist.totalTracks > 0
                        ? (tracks.length / playlist.totalTracks).clamp(0.0, 1.0)
                        : null,
                  ),
                ),
              ),
            if (columns != null)
              TrackTableHeader(
                columns: columns,
                sort: sort,
                onSort: (key) => _setSort(sort.tap(key)),
              ),
            if (visible.isEmpty)
              CollectionPlaceholder(
                message: l10n.trackSearchNoResults(_query.trim()),
                icon: Icons.search_off_rounded,
              )
            else
              // Fixed-height list: the row height is measured from a
              // prototype row (adapts to font scaling). Long playlists need no
              // per-row measurement or total length estimate while
              // scrolling, the scrollbar ratio stays stable, and dragging the
              // scrollbar to the middle only lays out the visible rows.
              Builder(
                builder: (context) {
                  final list = SliverPrototypeExtentList(
                    prototypeItem: TrackTile(
                      track: visible.first,
                      index: visible.length,
                      showCover: true,
                      columns: columns,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildTile(
                        visible[index],
                        index,
                        queue: sorted,
                        ctx: playbackContext,
                        waitForRefresh: waitForRefresh,
                        columns: columns,
                        ownPlaylistId: isOwn ? playlist.id : null,
                      ),
                      childCount: visible.length,
                    ),
                  );
                  if (columns != null) {
                    final stickyTop =
                        64.0 +
                        TrackTableHeader.height +
                        MediaQuery.paddingOf(context).top;
                    return SliverTopClip(top: stickyTop, sliver: list);
                  }
                  return list;
                },
              ),
          ],

          const ContentBottomSpacer(),
        ],
      ),
    );
  }

  /// This page's playback context; marked when sorted, so Connect playback
  /// sends the whole list and the remote device plays in the user's order
  /// (see ConnectPlayRequest.from).
  static PlaybackContext _contextFor(
    SpotifyPlaylist playlist, {
    required String title,
    required bool isLikedSongs,
    required TrackSort sort,
    required List<SpotifyTrack> tracks,
    String? radioSeedName,
  }) => sort.mark(
    isLikedSongs
        ? PlaybackContext.collection(title, uri: LibraryProvider.likedSongsUri)
        : radioSeedName != null
        // Radio: the name is the seed track or artist
        ? PlaybackContext.radio(radioSeedName, uri: playlist.contextUri)
        : PlaybackContext.playlist(playlist.name, uri: playlist.contextUri),
    tracks,
  );

  /// Play tapped while the playlist is still refreshing (starting from
  /// [start] when non-null): waits for this refresh to finish, then re-sorts
  /// the latest complete playlist and plays it. The list at hand may be an
  /// old snapshot cached on this device or only the first few batches, and
  /// playing from it would leave the queue out of step with the playlist
  /// (wrong order, only a few hundred tracks under Connect).
  /// If the refresh fails (e.g. offline), plays from the cache at hand with
  /// a short notice. With repeated taps only the last one plays.
  Future<void> _playWhenLoaded({SpotifyTrack? start}) async {
    final playback = context.read<PlaybackProvider>();
    final library = context.read<LibraryProvider>();
    final request = ++_playRequest;
    final isLikedSongs = widget.playlist.id == LibraryProvider.likedSongsId;
    setState(() => _playPending = true);
    if (_refreshing) await _loadDone;
    if (isLikedSongs) await library.whenLoaded();
    if (!mounted || request != _playRequest) return;
    setState(() => _playPending = false);

    final playlist =
        _fetched ?? _snapshotOf(library.findPlaylist(widget.playlist.id));
    final tracks = playlist.tracks;
    if (tracks.isEmpty) return;
    if (_refreshFailed || (isLikedSongs && library.loadError != null)) {
      AppToast.show(
        context,
        context.l10n.playlistPlayingCachedCopy,
        icon: Icons.cloud_off_rounded,
      );
    }
    final (queue, ctx) = _sortedQueue(playlist);
    if (start == null) {
      await playback.playContext(queue, ctx);
    } else {
      // After refreshing, switch to the same track in the new list; if the
      // new list no longer has it, start from it anyway
      final fresh = queue.firstWhere(
        (t) => t.id == start.id,
        orElse: () => start,
      );
      await playback.playTrack(fresh, contextQueue: queue, context: ctx);
    }
  }

  /// [playlist]'s tracks in the sort chosen for it, and the context to play
  /// them with.
  (List<SpotifyTrack>, PlaybackContext) _sortedQueue(SpotifyPlaylist playlist) {
    final tracks = playlist.tracks;
    final isLikedSongs = widget.playlist.id == LibraryProvider.likedSongsId;
    final savedSort = context
        .read<PreferencesProvider?>()
        ?.prefs
        .playlistTrackSorts[widget.playlist.id];
    final sort = (_unsavedSort ?? TrackSort.decode(savedSort)).availableFor(
      tracks,
    );
    final ctx = _contextFor(
      playlist,
      title: isLikedSongs ? context.l10n.likedSongs : playlist.name,
      isLikedSongs: isLikedSongs,
      sort: sort,
      radioSeedName: widget.radioSeedName,
      tracks: tracks,
    );
    return (_sortedTracks(tracks, sort), ctx);
  }

  void _setSort(TrackSort sort) {
    final prefs = context.read<PreferencesProvider?>();
    if (prefs == null || widget.playlist.id.isEmpty) {
      setState(() => _unsavedSort = sort);
    } else {
      prefs.update(
        prefs.prefs.withPlaylistTrackSort(widget.playlist.id, sort.encode()),
      );
    }
    unawaited(_reorderPlayback());
  }

  /// When this playlist is what is playing, the songs that follow take the
  /// new sort too. Otherwise the queue would go on in the old order, and the
  /// play button could not change that: for the current playlist it only
  /// pauses and resumes.
  Future<void> _reorderPlayback() async {
    final playback = context.read<PlaybackProvider>();
    final library = context.read<LibraryProvider>();
    final isLikedSongs = widget.playlist.id == LibraryProvider.likedSongsId;
    bool playing() => playback.isFromContext(
      isLikedSongs ? LibraryProvider.likedSongsUri : widget.playlist.contextUri,
    );
    if (!playing()) return;
    // The list at hand may be incomplete (see _playWhenLoaded)
    if (_refreshing) await _loadDone;
    if (isLikedSongs) await library.whenLoaded();
    if (!mounted || !playing()) return;
    final playlist =
        _fetched ?? _snapshotOf(library.findPlaylist(widget.playlist.id));
    if (playlist.tracks.isEmpty) return;
    final (queue, ctx) = _sortedQueue(playlist);
    await playback.reorderContext(queue, ctx);
  }

  void _setCompact(bool compact) {
    final prefs = context.read<PreferencesProvider>();
    prefs.update(prefs.prefs.copyWith(compactTrackList: compact));
  }

  Widget _buildSelectionBar(
    BuildContext context, {
    required SpotifyPlaylist playlist,
    required List<SpotifyTrack> visible,
    required bool isExternalBackupLikedSongs,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final visibleIds = visible
        .map((t) => t.id)
        .where((id) => id.isNotEmpty)
        .toList();
    final allSelected =
        visibleIds.isNotEmpty && visibleIds.every(_selectedTrackIds.contains);
    final selectedTracks = [
      for (final t in visible)
        if (_selectedTrackIds.contains(t.id)) t,
    ];

    Future<void> likeSelectedTracks() async {
      if (selectedTracks.isEmpty) return;
      final backup = context.read<PlaylistBackupService?>();
      final library = context.read<LibraryProvider>();
      var added = 0;
      if (backup != null) {
        added = await backup.importSelectedTracksToLiked(selectedTracks);
      } else {
        for (final t in selectedTracks.reversed) {
          if (t.id.isNotEmpty && !library.isLiked(t.id)) {
            library.toggleLike(t);
            added++;
          }
        }
      }
      if (!context.mounted) return;
      AppToast.show(
        context,
        isExternalBackupLikedSongs
            ? context.l10n.backupLikedMerged(
                context.l10n.songCount(selectedTracks.length),
                added,
              )
            : context.l10n.backupLikedSaved(
                context.l10n.songCount(selectedTracks.length),
                added,
              ),
        icon: Icons.favorite_rounded,
        tone: ToastTone.success,
      );
    }

    void importAsPlaylist() {
      if (selectedTracks.isEmpty) return;
      final library = context.read<LibraryProvider>();
      final imported = playlist.copyWith(
        id: 'imported_${DateTime.now().millisecondsSinceEpoch}',
        uri: '',
        tracks: selectedTracks,
        totalTracks: selectedTracks.length,
      );
      library.upsertLocalPlaylist(imported);
      AppToast.show(
        context,
        context.l10n.backupImportedAsPlaylist(
          context.l10n.songCount(selectedTracks.length),
          playlist.name,
        ),
        icon: Icons.playlist_add_check_rounded,
        tone: ToastTone.success,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppButton.icon(
                style: M3EButtonStyle.text,
                onPressed: () {
                  setState(() {
                    if (allSelected) {
                      _selectedTrackIds.removeAll(visibleIds);
                    } else {
                      _selectedTrackIds.addAll(visibleIds);
                    }
                  });
                },
                icon: Icon(
                  allSelected
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 20,
                ),
                label: Text(
                  allSelected
                      ? context.l10n.backupDeselectAll
                      : context.l10n.menuSelectAll,
                ),
              ),
              Text(
                context.l10n.backupSelectedCount(
                  selectedTracks.length,
                  visible.length,
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              AppButton.icon(
                style: M3EButtonStyle.filled,
                onPressed: selectedTracks.isEmpty ? null : likeSelectedTracks,
                icon: const Icon(Icons.favorite_rounded, size: 18),
                label: Text(
                  isExternalBackupLikedSongs
                      ? context.l10n.backupMergeLikedShort
                      : context.l10n.backupSaveSelected(selectedTracks.length),
                ),
              ),
              if (isExternalBackupLikedSongs)
                AppButton.icon(
                  style: M3EButtonStyle.outlined,
                  onPressed: selectedTracks.isEmpty ? null : importAsPlaylist,
                  icon: const Icon(Icons.library_add_rounded, size: 18),
                  label: Text(context.l10n.backupImportAsPlaylistShort),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// [queue] is the full sorted playlist (playback continues from the full
  /// list even while searching); [index] is the position in the displayed
  /// list.
  Widget _buildTile(
    SpotifyTrack track,
    int index, {
    required List<SpotifyTrack> queue,
    required PlaybackContext ctx,
    required bool waitForRefresh,
    required TrackTableColumns? columns,
    required String? ownPlaylistId,
  }) {
    Widget tile = TrackTile(
      key: ValueKey(track.id),
      track: track,
      index: index + 1,
      showCover: true,
      contextQueue: queue,
      playbackContext: ctx,
      columns: columns,
      onTap: waitForRefresh ? () => _playWhenLoaded(start: track) : null,
    );
    if (_selecting) {
      final selected = _selectedTrackIds.contains(track.id);
      tile = Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: AppCheckbox(
              value: selected,
              onChanged: (v) {
                setState(() {
                  if (v == true) {
                    _selectedTrackIds.add(track.id);
                  } else {
                    _selectedTrackIds.remove(track.id);
                  }
                });
              },
            ),
          ),
          Expanded(child: tile),
        ],
      );
      return _ownPlaylistSwipe(tile, track, ownPlaylistId);
    }

    // Swipe gestures from custom features: swipe right to play next, swipe
    // left to add to / remove from the library.
    // Checked in the row's own build (this is a list delegate callback,
    // where select cannot be used).
    final row = tile;
    return Builder(
      key: ValueKey('row_${track.id}'),
      builder: (context) {
        if (!TrackSwipeGestures.active(context)) {
          return _ownPlaylistSwipe(row, track, ownPlaylistId);
        }
        final swipeToLibrary =
            context.read<PreferencesProvider?>()?.prefs.swipeToLibrary ?? false;
        final scheme = Theme.of(context).colorScheme;
        return TrackSwipeGestures(
          track: track,
          // In a user-created playlist without swipe-left-to-save enabled,
          // swiping left still removes from the playlist
          trailingOverride: ownPlaylistId != null && !swipeToLibrary
              ? TrackSwipeAction(
                  icon: Icons.delete_rounded,
                  iconColor: scheme.onErrorContainer,
                  circleColor: scheme.errorContainer,
                  semanticLabel: context.l10n.commonRemove,
                  onTriggered: () => context
                      .read<LibraryProvider>()
                      .removeTrackFromPlaylist(ownPlaylistId, track.id),
                )
              : null,
          child: row,
        );
      },
    );
  }

  Widget _ownPlaylistSwipe(
    Widget tile,
    SpotifyTrack track,
    String? ownPlaylistId,
  ) {
    if (ownPlaylistId == null) return tile;

    // User-created playlists support swipe-left to remove a track. Rows in a
    // fixed-height list cannot shrink, so the track is removed right after
    // swiping out (no collapse animation)
    return Dismissible(
      key: ValueKey('own_${track.id}'),
      direction: DismissDirection.endToStart,
      resizeDuration: null,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: Theme.of(context).colorScheme.errorContainer,
        child: Icon(
          Icons.delete_rounded,
          color: Theme.of(context).colorScheme.onErrorContainer,
        ),
      ),
      onDismissed: (_) => context
          .read<LibraryProvider>()
          .removeTrackFromPlaylist(ownPlaylistId, track.id),
      child: tile,
    );
  }
}

/// Header meta info: description (one line) + author · song count and total
/// duration.
class _PlaylistMeta extends StatelessWidget {
  final String description;
  final String ownerName;
  final String summary;

  const _PlaylistMeta({
    required this.description,
    required this.ownerName,
    required this.summary,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (description.isNotEmpty) ...[
          Text(
            description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            CircleAvatar(
              radius: 12,
              backgroundColor: context.tokens.accent,
              child: Icon(
                Icons.music_note_rounded,
                color: context.tokens.onAccent,
                size: 14,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                ownerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Flexible(
              child: Text(
                ' · $summary',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Gradient heart cover for Liked Songs (no network image needed).
class _LikedSongsCover extends StatelessWidget {
  const _LikedSongsCover();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 180,
      height: 180,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: kLikedSongsGradient,
      ),
      child: const Icon(Icons.favorite_rounded, color: Colors.white, size: 72),
    );
  }
}

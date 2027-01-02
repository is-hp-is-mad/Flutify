import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../models/playlist.dart';
import '../../../models/share_target.dart';
import '../../../models/track.dart';
import '../../../models/track_sort.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/backup/playlist_backup_service.dart';
import '../../../services/spotify_api_service.dart';
import '../../screens/auth/login_screen.dart';
import '../../widgets/toast/app_toast.dart';
import '../tv_actions.dart';
import '../tv_collection.dart';
import '../tv_controls.dart';
import '../tv_menu.dart';
import 'tv_player_page.dart';
import 'tv_watch_feed_page.dart';

/// A playlist on a TV, Liked Songs included.
///
/// Loads and plays like `PlaylistDetailScreen`: what is stored on the device
/// shows at once, and playing waits for what the server has to say.
class TvPlaylistPage extends StatefulWidget {
  final SpotifyPlaylist playlist;
  final String? radioSeedName;
  final bool initialSelecting;

  const TvPlaylistPage({
    super.key,
    required this.playlist,
    this.radioSeedName,
    this.initialSelecting = false,
  });

  @override
  State<TvPlaylistPage> createState() => _TvPlaylistPageState();
}

class _TvPlaylistPageState extends State<TvPlaylistPage> {
  SpotifyPlaylist? _fetched;
  bool _loading = false;
  bool _refreshing = false;
  bool _refreshFailed = false;
  Future<void>? _loadDone;
  StreamSubscription<SpotifyPlaylist>? _subscription;
  Object? _error;

  bool _playPending = false;
  int _playRequest = 0;
  String _query = '';
  TrackSort? _unsavedSort;
  late bool _selecting = widget.initialSelecting;
  final Set<String> _selected = {};

  List<SpotifyTrack>? _sortedFrom;
  TrackSort? _sortedBy;
  List<SpotifyTrack> _sorted = const [];

  String get _id => widget.playlist.id;
  bool get _isLiked => _id == LibraryProvider.likedSongsId;
  bool get _isBackupLiked => _id.startsWith(BackupAccount.backupLikedPrefix);

  @override
  void initState() {
    super.initState();
    final library = context.read<LibraryProvider>();
    if (_selecting) _selectAll(widget.playlist.tracks);
    if (_isLiked || _isBackupLiked || library.isOwnPlaylist(_id)) return;
    final known =
        widget.playlist.tracks.isNotEmpty ||
        (library.findPlaylist(_id)?.tracks.isNotEmpty ?? false);
    unawaited(_fetch(quiet: known));
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  Future<void> _fetch({bool quiet = false}) async {
    await _subscription?.cancel();
    if (!mounted) return;
    setState(() {
      _loading = !quiet;
      _error = null;
      _refreshing = true;
      _refreshFailed = false;
    });
    final done = Completer<void>();
    _loadDone = done.future;
    void finish([Object? error]) {
      if (mounted) {
        setState(() {
          _loading = false;
          _refreshing = false;
          if (error == null) return;
          _refreshFailed = true;
          if (_fetched == null && _known.tracks.isEmpty) _error = error;
        });
      }
      if (!done.isCompleted) done.complete();
    }

    _subscription = context
        .read<SpotifyApiService>()
        .watchPlaylist(_id)
        .listen(
          (playlist) {
            if (!mounted) return;
            setState(() {
              _fetched = playlist;
              _loading = false;
            });
          },
          onError: (Object error) => finish(error),
          onDone: finish,
        );
  }

  /// What the device knows about it until the server answers.
  SpotifyPlaylist get _known {
    final stored = context.read<LibraryProvider>().findPlaylist(_id);
    return stored == null ||
            (stored.tracks.isEmpty && widget.playlist.tracks.isNotEmpty)
        ? widget.playlist
        : stored;
  }

  SpotifyPlaylist get _playlist => _fetched ?? _known;

  TrackSort _sortOf(List<SpotifyTrack> tracks) {
    final saved = context
        .read<PreferencesProvider?>()
        ?.prefs
        .playlistTrackSorts[_id];
    return (_unsavedSort ?? TrackSort.decode(saved)).availableFor(tracks);
  }

  List<SpotifyTrack> _inOrder(List<SpotifyTrack> tracks, TrackSort sort) {
    if (!identical(tracks, _sortedFrom) || sort != _sortedBy) {
      _sortedFrom = tracks;
      _sortedBy = sort;
      _sorted = sort.apply(tracks);
    }
    return _sorted;
  }

  (List<SpotifyTrack>, PlaybackContext) _queue() {
    final playlist = _playlist;
    final tracks = playlist.tracks;
    final sort = _sortOf(tracks);
    final seed = widget.radioSeedName;
    final source = _isLiked
        ? PlaybackContext.collection(
            context.l10n.likedSongs,
            uri: LibraryProvider.likedSongsUri,
          )
        : seed != null
        ? PlaybackContext.radio(seed, uri: playlist.contextUri)
        : PlaybackContext.playlist(playlist.name, uri: playlist.contextUri);
    return (_inOrder(tracks, sort), sort.mark(source, tracks));
  }

  Future<void> _play({SpotifyTrack? start, bool? shuffle}) async {
    final playback = context.read<PlaybackProvider>();
    final library = context.read<LibraryProvider>();
    final request = ++_playRequest;
    setState(() => _playPending = true);
    if (_refreshing) await _loadDone;
    if (_isLiked) await library.whenLoaded();
    if (!mounted || request != _playRequest) return;
    setState(() => _playPending = false);
    if (_playlist.tracks.isEmpty) return;
    if (_refreshFailed || (_isLiked && library.loadError != null)) {
      AppToast.show(
        context,
        context.l10n.playlistPlayingCachedCopy,
        icon: Icons.cloud_off_rounded,
      );
    }
    if (shuffle != null && playback.shuffle != shuffle) {
      playback.setShuffle(shuffle);
    }
    final (queue, source) = _queue();
    if (start == null) {
      unawaited(playback.playContext(queue, source));
    } else {
      final fresh = queue.firstWhere(
        (t) => t.id == start.id,
        orElse: () => start,
      );
      unawaited(
        playback.playTrack(fresh, contextQueue: queue, context: source),
      );
    }
    TvPlayerPage.open(context);
  }

  void _setSort(TrackSort sort) {
    final prefs = context.read<PreferencesProvider?>();
    if (prefs == null || _id.isEmpty) {
      setState(() => _unsavedSort = sort);
    } else {
      prefs.update(prefs.prefs.withPlaylistTrackSort(_id, sort.encode()));
    }
    unawaited(_reorderPlayback());
  }

  /// What plays from this playlist goes on in the new order.
  Future<void> _reorderPlayback() async {
    final playback = context.read<PlaybackProvider>();
    final library = context.read<LibraryProvider>();
    bool playing() => playback.isFromContext(
      _isLiked ? LibraryProvider.likedSongsUri : widget.playlist.contextUri,
    );
    if (!playing()) return;
    if (_refreshing) await _loadDone;
    if (_isLiked) await library.whenLoaded();
    if (!mounted || !playing() || _playlist.tracks.isEmpty) return;
    final (queue, source) = _queue();
    await playback.reorderContext(queue, source);
  }

  // ---------------------------------------------------------------------------
  // Menus
  // ---------------------------------------------------------------------------

  Future<void> _more() async {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    final playlist = _playlist;
    final own = library.isOwnPlaylist(_id);
    final official = !_isLiked && !_isBackupLiked && !own;
    final share = ShareTarget.playlist(playlist);
    final action = await showTvMenu<String>(
      context,
      title: _isLiked ? l10n.likedSongs : playlist.name,
      items: [
        if (playlist.tracks.isNotEmpty) ...[
          TvMenuItem('sort', l10n.trackSortBy, icon: Icons.sort_rounded),
          TvMenuItem(
            'search',
            l10n.trackSearchHint,
            icon: Icons.search_rounded,
          ),
        ],
        if (!_isLiked && playlist.tracks.isNotEmpty)
          TvMenuItem(
            'select',
            l10n.backupPickTracks,
            icon: Icons.checklist_rounded,
          ),
        if (official)
          TvMenuItem(
            'feed',
            l10n.watchFeedDiscoverTitle,
            icon: Icons.smart_display_outlined,
          ),
        if (!_isBackupLiked && share.isShareable)
          TvMenuItem('share', l10n.commonShare, icon: Icons.ios_share_rounded),
        if (!_isLiked && !_isBackupLiked && !own)
          TvMenuItem('refresh', l10n.tvRefresh, icon: Icons.refresh_rounded),
        if (own)
          TvMenuItem(
            'delete',
            l10n.playlistDelete,
            icon: Icons.delete_outline_rounded,
          ),
      ],
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'sort':
        await _pickSort();
      case 'search':
        final query = await showTvTextPrompt(
          context,
          title: l10n.trackSearchHint,
          initial: _query,
        );
        if (query != null && mounted) setState(() => _query = query);
      case 'select':
        setState(() {
          _selecting = true;
          if (_selected.isEmpty) _selectAll(playlist.tracks);
        });
      case 'feed':
        unawaited(
          TvWatchFeedPage.open(
            context,
            'spotify:watch-feed:playlist:$_id',
            title: playlist.name,
          ),
        );
      case 'share':
        await showTvShare(context, share);
      case 'refresh':
        unawaited(_fetch(quiet: _playlist.tracks.isNotEmpty));
      case 'delete':
        final sure = await showTvConfirm(
          context,
          title: l10n.playlistDelete,
          message: playlist.name,
          confirmLabel: l10n.playlistDelete,
          cancelLabel: l10n.commonCancel,
          destructive: true,
        );
        if (!sure || !mounted) return;
        library.deletePlaylist(_id);
        Navigator.of(context).pop();
    }
  }

  Future<void> _pickSort() async {
    final l10n = context.l10n;
    final tracks = _playlist.tracks;
    final now = _sortOf(tracks);
    final dated = tracks.any((t) => t.addedAt != null);
    final key = await showTvMenu<TrackSortKey>(
      context,
      title: l10n.trackSortBy,
      items: [
        for (final key in TrackSortKey.values)
          if (key != TrackSortKey.addedAt || dated)
            TvMenuItem(
              key,
              switch (key) {
                TrackSortKey.custom => l10n.trackSortCustom,
                TrackSortKey.title => l10n.trackColumnTitle,
                TrackSortKey.artist => l10n.trackColumnArtist,
                TrackSortKey.album => l10n.trackColumnAlbum,
                TrackSortKey.addedAt => l10n.trackColumnAddedAt,
                TrackSortKey.duration => l10n.trackColumnDuration,
              },
              // Chosen again, the same one goes the other way round
              icon: key != now.key || key == TrackSortKey.custom
                  ? null
                  : now.descending
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
              selected: key == now.key,
            ),
      ],
    );
    if (key == null || !mounted) return;
    _setSort(
      key == now.key && key != TrackSortKey.custom
          ? TrackSort(key, descending: !now.descending)
          : TrackSort.initial(key),
    );
  }

  Future<void> _trackMenu(SpotifyTrack track) {
    final own = context.read<LibraryProvider>().isOwnPlaylist(_id);
    return TvActions.trackMenu(
      context,
      track,
      extra: [
        if (own)
          TvMenuItem(
            'remove',
            context.l10n.tvRemoveFromPlaylist,
            icon: Icons.playlist_remove_rounded,
          ),
      ],
      onExtra: (_) => context.read<LibraryProvider>().removeTrackFromPlaylist(
        _id,
        track.id,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Choosing several
  // ---------------------------------------------------------------------------

  void _selectAll(List<SpotifyTrack> tracks) => _selected.addAll([
    for (final t in tracks)
      if (t.id.isNotEmpty) t.id,
  ]);

  bool get _external =>
      _isBackupLiked &&
      (context.read<PlaylistBackupService?>()?.isExternalBackupLikedPlaylist(
            _id,
          ) ??
          true);

  List<TvButton> _selectionButtons(List<SpotifyTrack> visible) {
    final l10n = context.l10n;
    final chosen = [
      for (final t in visible)
        if (_selected.contains(t.id)) t,
    ];
    final all = visible.every((t) => t.id.isEmpty || _selected.contains(t.id));
    return [
      TvButton(
        icon: all
            ? Icons.check_box_rounded
            : Icons.check_box_outline_blank_rounded,
        label: all ? l10n.backupDeselectAll : l10n.menuSelectAll,
        onPressed: () => setState(
          () => all
              ? _selected.removeAll([for (final t in visible) t.id])
              : _selectAll(visible),
        ),
      ),
      TvButton(
        icon: Icons.favorite_rounded,
        label: _external
            ? l10n.backupMergeLikedShort
            : l10n.backupSaveSelected(chosen.length),
        onPressed: () => unawaited(_like(chosen)),
      ),
      if (_external)
        TvButton(
          icon: Icons.library_add_rounded,
          label: l10n.backupImportAsPlaylistShort,
          onPressed: () => _import(chosen),
        ),
      TvButton(
        icon: Icons.close_rounded,
        label: l10n.backupExitMultiSelect,
        onPressed: () => setState(() => _selecting = false),
      ),
    ];
  }

  Future<void> _like(List<SpotifyTrack> tracks) async {
    if (tracks.isEmpty) return;
    final l10n = context.l10n;
    final backup = context.read<PlaylistBackupService?>();
    final library = context.read<LibraryProvider>();
    var added = 0;
    if (backup != null) {
      added = await backup.importSelectedTracksToLiked(tracks);
    } else {
      for (final t in tracks.reversed) {
        if (t.id.isNotEmpty && !library.isLiked(t.id)) {
          library.toggleLike(t);
          added++;
        }
      }
    }
    if (!mounted) return;
    final songs = l10n.songCount(tracks.length);
    AppToast.show(
      context,
      _external
          ? l10n.backupLikedMerged(songs, added)
          : l10n.backupLikedSaved(songs, added),
      icon: Icons.favorite_rounded,
      tone: ToastTone.success,
    );
  }

  void _import(List<SpotifyTrack> tracks) {
    if (tracks.isEmpty) return;
    final playlist = _playlist;
    context.read<LibraryProvider>().upsertLocalPlaylist(
      playlist.copyWith(
        id: 'imported_${DateTime.now().millisecondsSinceEpoch}',
        uri: '',
        tracks: tracks,
        totalTracks: tracks.length,
      ),
    );
    AppToast.show(
      context,
      context.l10n.backupImportedAsPlaylist(
        context.l10n.songCount(tracks.length),
        playlist.name,
      ),
      icon: Icons.playlist_add_check_rounded,
      tone: ToastTone.success,
    );
  }

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Songs added and removed show at once
    context.select<LibraryProvider, SpotifyPlaylist?>(
      (l) => l.findPlaylist(_id),
    );
    context.select<PreferencesProvider?, String?>(
      (p) => p?.prefs.playlistTrackSorts[_id],
    );
    final saved = context.select<LibraryProvider, bool>(
      (l) => l.isPlaylistSaved(_id),
    );
    final library = context.read<LibraryProvider>();
    final own = library.isOwnPlaylist(_id);
    final playlist = _playlist;
    final tracks = playlist.tracks;
    final sorted = _inOrder(tracks, _sortOf(tracks));
    final visible = TrackSort.filter(sorted, _query);
    final total = playlist.totalTracks > tracks.length
        ? playlist.totalTracks
        : tracks.length;
    final length = tracks.fold<int>(0, (sum, t) => sum + t.durationMs);
    final shuffle = context.select<PlaybackProvider, bool>((p) => p.shuffle);
    final liked = _isLiked || _isBackupLiked;

    return PopScope(
      canPop: !_selecting && _query.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        setState(() => _selecting ? _selecting = false : _query = '');
      },
      child: TvCollection(
        imageUrl: liked ? '' : playlist.coverUrl,
        cover: liked
            ? const TvIconCover(
                icon: Icons.favorite_rounded,
                color: TvActions.likedColor,
              )
            : null,
        kind: l10n.typePlaylist,
        title: _isLiked ? l10n.likedSongs : playlist.name,
        details: [
          playlist.ownerName,
          if (total > 0)
            l10n.countAndDuration(
              l10n.songCount(total),
              Formatters.formatLongDuration(l10n, length),
            ),
        ],
        buttonSet: _selecting,
        buttons: _selecting
            ? _selectionButtons(visible)
            : [
                TvButton(
                  icon: Icons.play_arrow_rounded,
                  label: l10n.mediaPlay,
                  busy: _playPending,
                  onPressed: () => unawaited(_play(shuffle: false)),
                ),
                TvButton(
                  icon: Icons.shuffle_rounded,
                  label: l10n.tvShufflePlay,
                  active: shuffle,
                  onPressed: () => unawaited(_play(shuffle: true)),
                ),
                if (!liked && !own)
                  TvButton(
                    icon: saved
                        ? Icons.check_circle_rounded
                        : Icons.add_circle_outline_rounded,
                    label: saved ? l10n.tvSaved : l10n.libraryAdd,
                    active: saved,
                    onPressed: () => library.togglePlaylistSaved(playlist),
                  ),
                TvButton(
                  icon: Icons.more_horiz_rounded,
                  label: l10n.tvMore,
                  onPressed: () => unawaited(_more()),
                ),
              ],
        count: visible.length,
        progress: _refreshing && !_loading && total > tracks.length
            ? tracks.length / total
            : null,
        header: _query.isNotEmpty
            ? Text(
                '“$_query”  ${l10n.songCount(visible.length)}',
                style: const TextStyle(fontSize: 16),
              )
            : _selecting
            ? Text(
                l10n.backupSelectedCount(
                  visible.where((t) => _selected.contains(t.id)).length,
                  visible.length,
                ),
                style: const TextStyle(fontSize: 16),
              )
            : null,
        hint: _selecting ? '' : l10n.tvHoldForMore,
        placeholder: _loading
            ? const TvMessage.loading()
            : _error != null
            ? _error == SpotifyDataException.notSignedIn
                  ? TvMessage(
                      title: l10n.detailSignInRequired,
                      buttons: [
                        TvButton(
                          icon: Icons.login_rounded,
                          label: l10n.shellSignIn,
                          onPressed: () async {
                            if (await LoginScreen.open(context)) {
                              unawaited(_fetch());
                            }
                          },
                        ),
                      ],
                    )
                  : tvLoadFailed(context, () => unawaited(_fetch()))
            : TvMessage(
                icon: _isLiked
                    ? Icons.favorite_border_rounded
                    : Icons.queue_music_rounded,
                message: _query.isNotEmpty
                    ? l10n.trackSearchNoResults(_query)
                    : _isLiked
                    ? l10n.playlistLikedEmpty
                    : own
                    ? l10n.playlistOwnEmpty
                    : l10n.playlistEmpty,
              ),
        builder: (context, i, selected) => TvTrackRow(
          track: visible[i],
          index: i + 1,
          selected: selected,
          checked: _selecting ? _selected.contains(visible[i].id) : null,
        ),
        onOk: (i) {
          final track = visible[i];
          if (!_selecting) {
            unawaited(_play(start: track));
            return;
          }
          setState(
            () => _selected.contains(track.id)
                ? _selected.remove(track.id)
                : _selected.add(track.id),
          );
        },
        onMenu: (i) => unawaited(_trackMenu(visible[i])),
      ),
    );
  }
}

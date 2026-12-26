import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/album.dart';
import '../models/artist.dart';
import '../models/editable_playlist.dart';
import '../models/image.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../services/backup/backup_ports.dart';
import '../services/library/library_source.dart';
import '../services/storage/library_cache_store.dart';

/// Your Library: liked songs, saved playlists, followed artists, saved
/// albums, and local playlists.
///
/// Data source ([LibrarySource], provided by `SpotifyApiService.library`):
/// - Signed in: [refresh] reads from the Spotify account at startup and after
///   sign-in / sign-out (desktop sessions use the internal `collection/v2`
///   API + rootlist, other sessions use the Web API). Likes / saves / follows
///   take effect locally first and are synced to the account in the
///   background.
/// - Signed out: the library is empty (there is no sample data any more).
/// - No source provided (unit tests / local only): only data persisted on
///   this device is used.
///
/// About playlists: account playlists come from the rootlist; saving /
/// unsaving someone else's playlist syncs to the account's rootlist.
/// Playlists created with "New playlist" or imported from a backup are first
/// kept on this device ([ownPlaylists] / local saves), and playlists saved in
/// older versions are local only too. All of these are listed in
/// [unsyncedPlaylists], and [syncPlaylistToAccount] writes them to the
/// account.
///
/// All lists are copy-on-write: every change produces a new List instance,
/// and getters return the same instance between changes. That way widgets
/// can safely `context.select` a whole list and rebuild only when it actually
/// changes. Callers must not modify the returned lists in place.
class LibraryProvider extends ChangeNotifier implements BackupLibraryPort {
  static const String likedSongsId = 'liked_songs_collection';
  static const String likedSongsUri = 'spotify:collection:tracks';

  /// Cache schema version: version 1 and earlier contained sample data; on
  /// upgrade the cache is cleared and only playlists created on this device
  /// are migrated.
  static const int _schema = 2;

  final LibraryCacheStore _storage;
  final LibrarySource? _source;

  /// Newest likes first (same order as Spotify's "Liked Songs").
  List<SpotifyTrack> _likedTracks = const [];
  Set<String> _likedIds = const {};

  /// Account playlists (rootlist) and local playlists (created / saved on
  /// this device). The public [playlists] = local ones first + account
  /// playlists.
  List<SpotifyPlaylist> _remotePlaylists = const [];
  List<SpotifyPlaylist> _localPlaylists = const [];
  List<SpotifyPlaylist> _playlists = const [];
  List<SpotifyArtist> _artists = const [];
  List<SpotifyAlbum> _albums = const [];

  SpotifyPlaylist? _likedSongsCache;

  bool _isLoading = false;
  bool _disposed = false;
  String? _loadError;
  String? _syncError;
  int _refreshGeneration = 0;

  /// The account's playlist list (rootlist) has been read successfully since
  /// this launch; before that we cannot tell which local playlists are
  /// unsynced.
  bool _remoteListed = false;

  LibraryProvider(this._storage, {this._source}) {
    _load();
    if (_source != null) unawaited(refresh());
  }

  @override
  void dispose() {
    _disposed = true;
    _finishLoading();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------
  @override
  List<SpotifyTrack> get likedTracks => _likedTracks;
  @override
  List<SpotifyPlaylist> get playlists => _playlists;
  List<SpotifyArtist> get artists => _artists;
  List<SpotifyAlbum> get albums => _albums;

  /// (Editable) playlists the user created on this device.
  List<SpotifyPlaylist> get ownPlaylists =>
      _playlists.where((p) => isOwnPlaylist(p.id)).toList();

  /// The library is being read from the account.
  @override
  bool get isLoading => _isLoading;

  Completer<void>? _loadedWaiter;

  /// While the library is being re-read from the account, waits until that
  /// read finishes (successfully or not); completes immediately when no read
  /// is in progress. On failure [loadError] is non-null and the cache is kept
  /// as usual.
  Future<void> whenLoaded() {
    if (!_isLoading) return Future<void>.value();
    return (_loadedWaiter ??= Completer<void>()).future;
  }

  void _finishLoading() {
    _isLoading = false;
    final waiter = _loadedWaiter;
    _loadedWaiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  /// Description of the most recent read failure (in Simplified Chinese);
  /// null after a success. On failure the last cached data is still shown.
  @override
  String? get loadError => _loadError;

  /// Description of the most recent "sync to account" failure (the like /
  /// save / follow took effect locally but was not written to the account).
  /// The UI can show it and call [clearSyncError].
  String? get syncError => _syncError;

  bool isOwnPlaylist(String id) => id.startsWith('local_');

  bool isLiked(String trackId) => _likedIds.contains(trackId);
  bool isPlaylistSaved(String id) => _playlists.any((p) => p.id == id);
  bool isFollowing(String artistId) => _artists.any((a) => a.id == artistId);
  bool isAlbumSaved(String id) => _albums.any((a) => a.id == id);

  /// Liked Songs presented as a playlist so the detail page can reuse it (the
  /// UI shows the name / description in the interface language).
  SpotifyPlaylist get likedSongsPlaylist {
    return _likedSongsCache ??= SpotifyPlaylist(
      id: likedSongsId,
      name: 'Liked Songs',
      uri: likedSongsUri,
      ownerName: _userName,
      images: const [
        SpotifyImage(
          url: 'https://misc.scdn.co/liked-songs/liked-songs-640.png',
        ),
      ],
      tracks: _likedTracks,
      totalTracks: _likedTracks.length,
      primaryColor: '#450af5',
    );
  }

  /// Finds a library playlist by id (including Liked Songs), so detail pages
  /// reflect changes live.
  SpotifyPlaylist? findPlaylist(String id) {
    if (id == likedSongsId) return likedSongsPlaylist;
    for (final p in _playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Display name of the current account (shown as the playlist owner).
  String get _userName => _storage.ownerDisplayName.isNotEmpty
      ? _storage.ownerDisplayName
      : _storage.ownerUsername;

  // ---------------------------------------------------------------------------
  // Reading from the account
  // ---------------------------------------------------------------------------

  /// Re-reads the library from the Spotify account (called at startup and
  /// after sign-in / sign-out).
  ///
  /// - Signed out: clears account data (local playlists are kept).
  /// - Signed in: the four kinds of data are read in parallel and each updates
  ///   the UI as soon as it succeeds. A failure in one kind does not affect
  ///   the others; the reason goes into [loadError] and that kind keeps
  ///   showing its cache.
  Future<void> refresh() async {
    final source = _source;
    if (source == null) return;
    final generation = ++_refreshGeneration;

    if (!source.isSignedIn) {
      _clearRemote();
      _finishLoading();
      _loadError = null;
      notifyListeners();
      return;
    }

    // Account changed: drop the previous account's cache right away so we
    // never briefly show someone else's library.
    if (_storage.libraryAccount != source.accountId) {
      _clearRemote();
      await _storage.setLibraryAccount(source.accountId);
      if (_disposed) return;
    }

    _isLoading = true;
    _loadError = null;
    notifyListeners();

    bool current() => !_disposed && generation == _refreshGeneration;
    void fail(Object e) => _loadError ??= e is LibrarySourceException
        ? e.toString()
        : '读取媒体库失败：$e';

    await Future.wait([
      _run(source.fetchLikedTracks, current, fail, (tracks) {
        _likedTracks = tracks;
        _likedIds = tracks.map((t) => t.id).toSet();
        _likedSongsCache = null;
        _storage.writeJsonList(
          LibraryCacheStore.keyLibraryLikedTracks,
          tracks.map((t) => t.toJson()),
        );
      }),
      _run(source.fetchPlaylists, current, fail, (playlists) {
        _remotePlaylists = playlists.map(_withOwnerName).toList();
        _remoteListed = true;
        _rebuildPlaylists();
        _storage.writeJsonList(
          LibraryCacheStore.keyLibraryPlaylists,
          _remotePlaylists.map((p) => p.toJson()),
        );
      }),
      _run(source.fetchAlbums, current, fail, (albums) {
        _albums = albums;
        _storage.writeJsonList(
          LibraryCacheStore.keyLibraryAlbums,
          albums.map((a) => a.toJson()),
        );
      }),
      _run(source.fetchArtists, current, fail, (artists) {
        _artists = artists;
        _storage.writeJsonList(
          LibraryCacheStore.keyLibraryArtists,
          artists.map((a) => a.toJson()),
        );
      }),
    ]);

    if (!current()) return;
    _finishLoading();
    notifyListeners();
  }

  /// Reads one kind of data: on success, [apply] it and notify the UI; on
  /// failure, record the reason and keep the cache. Stale results are
  /// discarded.
  Future<void> _run<T>(
    Future<T> Function() fetch,
    bool Function() current,
    void Function(Object error) fail,
    void Function(T value) apply,
  ) async {
    try {
      final value = await fetch();
      if (!current()) return;
      apply(value);
    } catch (e) {
      if (!current()) return;
      fail(e);
    }
    if (!current()) return;
    notifyListeners();
  }

  /// Rootlist owners are user names (canonical ids): this account's playlists
  /// show the display name, official playlists show Spotify.
  SpotifyPlaylist _withOwnerName(SpotifyPlaylist p) {
    final owner = p.ownerName;
    if (owner.isEmpty || owner == 'spotify') {
      return p.copyWith(ownerName: 'Spotify');
    }
    if (owner == _storage.ownerUsername) {
      return p.copyWith(ownerName: _userName);
    }
    return p;
  }

  void _clearRemote() {
    _likedTracks = const [];
    _likedIds = const {};
    _likedSongsCache = null;
    _remotePlaylists = const [];
    _remoteListed = false;
    _artists = const [];
    _albums = const [];
    _rebuildPlaylists();
    _storage.removeKey(LibraryCacheStore.keyLibraryLikedTracks);
    _storage.removeKey(LibraryCacheStore.keyLibraryPlaylists);
    _storage.removeKey(LibraryCacheStore.keyLibraryArtists);
    _storage.removeKey(LibraryCacheStore.keyLibraryAlbums);
    _storage.setLibraryAccount('');
  }

  void _rebuildPlaylists() {
    final localIds = _localPlaylists.map((p) => p.id).toSet();
    final localNames = _localPlaylists
        // Public playlists are kept by ID: one of the account's own playlists
        // that merely has the same name stays visible
        .where((p) => p.publicAccess != true)
        .map((p) => p.name.trim().toLowerCase())
        .where((n) => n.isNotEmpty)
        .toSet();
    _playlists = [
      ..._localPlaylists,
      ..._remotePlaylists.where(
        (p) =>
            !localIds.contains(p.id) &&
            !localNames.contains(p.name.trim().toLowerCase()),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Mutations
  // ---------------------------------------------------------------------------

  void clearSyncError() {
    if (_syncError == null) return;
    _syncError = null;
    notifyListeners();
  }

  /// Account playlists that [track] can be added to (for the "Add to
  /// playlist" menu). Empty when signed out or when reading failed; the menu
  /// still lists local playlists as usual.
  Future<List<EditablePlaylist>> editablePlaylistsFor(
    SpotifyTrack track,
  ) async {
    final source = _source;
    if (source == null || !source.isSignedIn) return const [];
    try {
      return await source.fetchEditablePlaylists(track);
    } catch (e) {
      debugPrint('[library] 读取可添加的歌单失败：$e');
      return const [];
    }
  }

  /// Adds [track] to the account playlist [playlist]; returns whether it
  /// succeeded.
  ///
  /// It only counts once the server confirms: this writes to the user's
  /// Spotify account, so there is no optimistic "change locally, then sync"
  /// update.
  Future<bool> addTrackToAccountPlaylist(
    EditablePlaylist playlist,
    SpotifyTrack track,
  ) async {
    final source = _source;
    if (source == null || !source.isSignedIn) return false;
    try {
      await source.addTrackToPlaylist(playlist.uri, track);
    } catch (e) {
      debugPrint('[library] 添加到歌单失败：$e');
      return false;
    }
    if (_disposed) return true;
    // Bump this playlist's track count in the library by one (the track list
    // is re-read when the playlist is opened).
    final index = _remotePlaylists.indexWhere((p) => p.id == playlist.id);
    if (index >= 0) {
      final current = _remotePlaylists[index];
      _remotePlaylists = [
        ..._remotePlaylists.sublist(0, index),
        current.copyWith(totalTracks: current.totalTracks + 1),
        ..._remotePlaylists.sublist(index + 1),
      ];
      _rebuildPlaylists();
      notifyListeners();
    }
    return true;
  }

  /// Syncs to the account in the background: a failure only records
  /// [syncError] (the local change is kept; the next [refresh] treats the
  /// account as the source of truth).
  void _sync(Future<void> Function(LibrarySource source) op) {
    final source = _source;
    if (source == null || !source.isSignedIn) return;
    op(source).catchError((Object e) {
      if (_disposed) return;
      _syncError = e is LibrarySourceException ? e.toString() : '同步失败：$e';
      notifyListeners();
    });
  }

  void toggleLike(SpotifyTrack track) {
    final liking = !_likedIds.contains(track.id);
    if (liking) {
      _likedTracks = [track.copyWith(addedAt: DateTime.now()), ..._likedTracks];
    } else {
      _likedTracks = _likedTracks.where((t) => t.id != track.id).toList();
    }
    _likedIds = _likedTracks.map((t) => t.id).toSet();
    _likedSongsCache = null;
    _storage.writeJsonList(
      LibraryCacheStore.keyLibraryLikedTracks,
      _likedTracks.map((t) => t.toJson()),
    );
    notifyListeners();
    _sync((s) => s.setTrackLiked(track, liking));
  }

  /// Saves / unsaves a playlist: takes effect locally right away, then syncs
  /// to the account's library (rootlist ADD / REM). Playlists created on this
  /// device (`local_`) do not exist in the account, so only local data
  /// changes.
  void togglePlaylistSaved(SpotifyPlaylist playlist) {
    final saving = !isPlaylistSaved(playlist.id);
    final inAccount = _remotePlaylists.any((p) => p.id == playlist.id);
    if (!saving) {
      _localPlaylists = _localPlaylists
          .where((p) => p.id != playlist.id)
          .toList();
      _remotePlaylists = _remotePlaylists
          .where((p) => p.id != playlist.id)
          .toList();
    } else {
      _localPlaylists = [playlist, ..._localPlaylists];
    }
    _rebuildPlaylists();
    _persistPlaylists();
    notifyListeners();
    if (isOwnPlaylist(playlist.id)) return;
    // Only send REM for playlists that really are in the account: saves from
    // older versions exist only on this device and were never in the account.
    if (saving || inAccount) {
      _sync((s) => s.setPlaylistSaved(playlist, saving));
    }
  }

  /// Playlists that exist only on this device and were never written to the
  /// account library: ones created locally, imported from a backup, or saved
  /// in older versions. Empty until the account's playlist list has been read
  /// successfully since this launch (we cannot tell before then).
  List<SpotifyPlaylist> get unsyncedPlaylists {
    final source = _source;
    if (source == null || !source.isSignedIn || !_remoteListed) return const [];
    final remoteIds = {for (final p in _remotePlaylists) p.id};
    return [
      for (final p in _localPlaylists)
        if (isOwnPlaylist(p.id) || !remoteIds.contains(p.id)) p,
    ];
  }

  /// Writes a local playlist to the current account: someone else's playlist
  /// is added to the library; a playlist created locally gets a playlist of
  /// the same name created in the account with its tracks written in. If
  /// someone else's playlist cannot be added (e.g. their private playlist) and
  /// there are local tracks, a copy with the same name is created in the
  /// account instead. Throws [LibrarySourceException] on failure (local data
  /// is unchanged).
  Future<void> syncPlaylistToAccount(SpotifyPlaylist playlist) async {
    final source = _source;
    if (source == null || !source.isSignedIn) {
      throw const LibrarySourceException(
        '未登录，无法同步到 Spotify 账号',
        null,
        LibraryErrorKind.notSignedIn,
      );
    }
    SpotifyPlaylist? copy;
    Future<SpotifyPlaylist> createCopy() async {
      final uri = await source.createPlaylist(playlist.name, playlist.tracks);
      // A new playlist: whether the original was public says nothing about it
      return SpotifyPlaylist(
        id: uri.split(':').last,
        name: playlist.name,
        uri: uri,
        description: playlist.description,
        ownerName: _userName,
        images: playlist.images,
        tracks: playlist.tracks,
        totalTracks: playlist.totalTracks,
        primaryColor: playlist.primaryColor,
      );
    }

    if (isOwnPlaylist(playlist.id)) {
      try {
        copy = await createCopy();
      } catch (e) {
        debugPrint('[library] 本机歌单「${playlist.name}」新建到账号失败：${_describe(e)}');
        rethrow;
      }
    } else {
      try {
        await source.setPlaylistSaved(playlist, true);
      } catch (e) {
        if (playlist.tracks.isEmpty) {
          debugPrint(
            '[library] 歌单「${playlist.name}」加入音乐库失败（本机没有曲目，无法建副本）：${_describe(e)}',
          );
          rethrow;
        }
        debugPrint('[library] 歌单加入音乐库失败，改为新建副本：${_describe(e)}');
        try {
          copy = await createCopy();
        } catch (e2) {
          debugPrint('[library] 新建副本也失败：${_describe(e2)}');
          rethrow;
        }
      }
    }
    if (_disposed) return;
    final synced = copy ?? playlist;
    if (copy != null) {
      // The account has the playlist under a new ID: remove the local copy,
      // otherwise the same name would hide the account playlist and it would
      // show as unsynced forever.
      _localPlaylists = _localPlaylists
          .where((p) => p.id != playlist.id)
          .toList();
      _persistPlaylists();
    }
    _remotePlaylists = [
      synced,
      ..._remotePlaylists.where((p) => p.id != synced.id),
    ];
    unawaited(
      _storage.writeJsonList(
        LibraryCacheStore.keyLibraryPlaylists,
        _remotePlaylists.map((p) => p.toJson()),
      ),
    );
    _rebuildPlaylists();
    notifyListeners();
  }

  /// Failure description for logs: includes the failing step and the
  /// server's reason (redacted).
  static String _describe(Object e) {
    if (e is! LibrarySourceException) return '$e';
    final step = e.step == null ? '' : '[${e.step!.name}] ';
    final detail = e.detail;
    return detail == null || detail.isEmpty
        ? '$step$e'
        : '$step${e.message}：$detail';
  }

  void toggleFollowArtist(SpotifyArtist artist) {
    final following = !isFollowing(artist.id);
    _artists = following
        ? [artist, ..._artists]
        : _artists.where((a) => a.id != artist.id).toList();
    _storage.writeJsonList(
      LibraryCacheStore.keyLibraryArtists,
      _artists.map((a) => a.toJson()),
    );
    notifyListeners();
    _sync((s) => s.setArtistFollowed(artist, following));
  }

  void toggleAlbumSaved(SpotifyAlbum album) {
    final saving = !isAlbumSaved(album.id);
    _albums = saving
        ? [album, ..._albums]
        : _albums.where((a) => a.id != album.id).toList();
    _storage.writeJsonList(
      LibraryCacheStore.keyLibraryAlbums,
      _albums.map((a) => a.toJson()),
    );
    notifyListeners();
    _sync((s) => s.setAlbumSaved(album, saving));
  }

  /// Merges two overlapping playlists (same ID or same name): keeps the
  /// primary playlist's ID and cover metadata, and merges tracks deduplicated
  /// by ID / URI.
  static SpotifyPlaylist mergePlaylists(
    SpotifyPlaylist base,
    SpotifyPlaylist incoming,
  ) => BackupLibraryPort.mergePlaylists(base, incoming);

  static bool _isSamePlaylist(SpotifyPlaylist a, SpotifyPlaylist b) =>
      BackupLibraryPort.isSamePlaylist(a, b);

  /// Bulk-likes tracks (for one-click backup import): merges locally in one
  /// go, writes storage once, and notifies the UI once. Syncing to Spotify
  /// runs track by track in the background, without hammering the API
  /// concurrently or blocking the UI. Returns the number added.
  @override
  int likeTracks(List<SpotifyTrack> tracks) {
    final now = DateTime.now();
    final seen = <String>{..._likedIds};
    final added = <SpotifyTrack>[
      for (final t in tracks)
        if (t.id.isNotEmpty && seen.add(t.id)) t.copyWith(addedAt: now),
    ];
    if (added.isEmpty) return 0;
    _likedTracks = [...added, ..._likedTracks];
    _likedIds = seen;
    _likedSongsCache = null;
    _storage.writeJsonList(
      LibraryCacheStore.keyLibraryLikedTracks,
      _likedTracks.map((t) => t.toJson()),
    );
    notifyListeners();
    final source = _source;
    if (source != null && source.isSignedIn) {
      final account = source.accountId;
      unawaited(() async {
        for (final t in added) {
          // While syncing one by one: stop on sign-out / account switch;
          // songs the user unliked meanwhile are not written back.
          if (_disposed || !source.isSignedIn || source.accountId != account) {
            return;
          }
          if (!_likedIds.contains(t.id)) continue;
          try {
            await source.setTrackLiked(t, true);
          } catch (e) {
            if (_disposed) return;
            _syncError = e is LibrarySourceException ? e.toString() : '同步失败：$e';
            notifyListeners();
            return;
          }
        }
      }());
    }
    return added.length;
  }

  /// Bulk-merges backup playlists (for one-click import): merges each by the
  /// rules of [upsertLocalPlaylist], persisting and notifying only once.
  @override
  void upsertLocalPlaylists(List<SpotifyPlaylist> playlists) {
    if (playlists.isEmpty) return;
    for (final p in playlists) {
      _mergeLocalPlaylist(p);
    }
    _rebuildPlaylists();
    _persistPlaylists();
    notifyListeners();
  }

  /// Merges a backed-up playlist into the local playlists (if a playlist with
  /// the same ID or name exists, merges and deduplicates tracks; otherwise
  /// inserts it at the top and persists). A public playlist is kept by ID
  /// instead, see [_keepById].
  void upsertLocalPlaylist(SpotifyPlaylist playlist) {
    _mergeLocalPlaylist(playlist);
    _rebuildPlaylists();
    _persistPlaylists();
    notifyListeners();
  }

  /// Keeps a public playlist under its own ID: the saved tracks are only what
  /// is shown until Spotify answers, so a newer copy replaces them instead of
  /// being merged. Nothing to do when the account already has the playlist.
  void _keepById(SpotifyPlaylist playlist) {
    final index = _localPlaylists.indexWhere((p) => p.id == playlist.id);
    if (index >= 0) {
      final current = _localPlaylists[index];
      _localPlaylists = [..._localPlaylists]
        ..[index] = playlist.tracks.isEmpty
            ? playlist.copyWith(tracks: current.tracks)
            : playlist;
    } else if (!_remotePlaylists.any((p) => p.id == playlist.id)) {
      _localPlaylists = [playlist, ..._localPlaylists];
    }
  }

  void _mergeLocalPlaylist(SpotifyPlaylist playlist) {
    if (playlist.publicAccess == true) {
      _keepById(playlist);
      return;
    }
    final localIdx = _localPlaylists.indexWhere(
      (p) => _isSamePlaylist(p, playlist),
    );
    final remoteMatch = _remotePlaylists
        .where((p) => _isSamePlaylist(p, playlist))
        .firstOrNull;
    if (localIdx >= 0) {
      var merged = mergePlaylists(_localPlaylists[localIdx], playlist);
      if (remoteMatch != null) {
        merged = mergePlaylists(remoteMatch, merged);
      }
      _localPlaylists = [..._localPlaylists]..[localIdx] = merged;
    } else if (remoteMatch != null) {
      final merged = mergePlaylists(remoteMatch, playlist);
      _localPlaylists = [merged, ..._localPlaylists];
    } else {
      _localPlaylists = [playlist, ..._localPlaylists];
    }
  }

  /// Creates a playlist (stored on this device only) and returns the result.
  SpotifyPlaylist createPlaylist(String name) {
    final id = 'local_${DateTime.now().microsecondsSinceEpoch}';
    final playlist = SpotifyPlaylist(
      id: id,
      name: name.trim().isEmpty
          ? 'My Playlist #${ownPlaylists.length + 1}'
          : name.trim(),
      uri: 'spotify:playlist:$id',
      ownerName: _userName,
    );
    _localPlaylists = [playlist, ..._localPlaylists];
    _rebuildPlaylists();
    _persistPlaylists();
    notifyListeners();
    return playlist;
  }

  /// Adds to a local playlist; returns false if the track is already there or
  /// the playlist does not exist.
  bool addTrackToPlaylist(String playlistId, SpotifyTrack track) {
    final index = _localPlaylists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return false;
    final playlist = _localPlaylists[index];
    if (playlist.tracks.any((t) => t.id == track.id)) return false;

    final tracks = [
      ...playlist.tracks,
      track.copyWith(addedAt: DateTime.now()),
    ];
    final updated = playlist.copyWith(
      tracks: tracks,
      totalTracks: tracks.length,
      // A user-created playlist without a cover uses the first track's album
      // cover (Spotify's behavior).
      images: playlist.images.isEmpty ? track.album?.images : null,
    );
    _localPlaylists = [..._localPlaylists]..[index] = updated;
    _rebuildPlaylists();
    _persistPlaylists();
    notifyListeners();
    return true;
  }

  void removeTrackFromPlaylist(String playlistId, String trackId) {
    final index = _localPlaylists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return;
    final playlist = _localPlaylists[index];
    final tracks = playlist.tracks.where((t) => t.id != trackId).toList();
    _localPlaylists = [..._localPlaylists]
      ..[index] = playlist.copyWith(tracks: tracks, totalTracks: tracks.length);
    _rebuildPlaylists();
    _persistPlaylists();
    notifyListeners();
  }

  void deletePlaylist(String playlistId) {
    _localPlaylists = _localPlaylists.where((p) => p.id != playlistId).toList();
    _remotePlaylists = _remotePlaylists
        .where((p) => p.id != playlistId)
        .toList();
    _rebuildPlaylists();
    _persistPlaylists();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------
  void _persistPlaylists() {
    _storage.writeJsonList(
      LibraryCacheStore.keyLibraryLocalPlaylists,
      _localPlaylists.map((p) => p.toJson()),
    );
  }

  void _load() {
    // Old cache (with sample data): discard it and migrate only playlists the
    // user created on this device (the local_ prefix).
    if (_storage.librarySchema < _schema) {
      final legacy = _storage
          .readJsonList(LibraryCacheStore.keyLibraryPlaylists)
          .map(SpotifyPlaylist.fromJson)
          .where((p) => isOwnPlaylist(p.id))
          .toList();
      for (final key in [
        LibraryCacheStore.keyLibraryLikedTracks,
        LibraryCacheStore.keyLibraryPlaylists,
        LibraryCacheStore.keyLibraryArtists,
        LibraryCacheStore.keyLibraryAlbums,
      ]) {
        _storage.removeKey(key);
      }
      if (legacy.isNotEmpty) {
        _storage.writeJsonList(
          LibraryCacheStore.keyLibraryLocalPlaylists,
          legacy.map((p) => p.toJson()),
        );
      }
      _storage.setLibrarySchema(_schema);
    }

    // With a source, the account cache is trusted only when signed in to the
    // same account; when signed out / switched accounts, discard it.
    final source = _source;
    final cacheValid =
        source == null ||
        (source.isSignedIn && _storage.libraryAccount == source.accountId);
    if (!cacheValid) {
      for (final key in [
        LibraryCacheStore.keyLibraryLikedTracks,
        LibraryCacheStore.keyLibraryPlaylists,
        LibraryCacheStore.keyLibraryArtists,
        LibraryCacheStore.keyLibraryAlbums,
      ]) {
        _storage.removeKey(key);
      }
    }

    _likedTracks = cacheValid
        ? _storage
              .readJsonList(LibraryCacheStore.keyLibraryLikedTracks)
              .map(SpotifyTrack.fromJson)
              .toList()
        : const [];
    _likedIds = _likedTracks.map((t) => t.id).toSet();
    _remotePlaylists = cacheValid
        ? _storage
              .readJsonList(LibraryCacheStore.keyLibraryPlaylists)
              .map(SpotifyPlaylist.fromJson)
              .toList()
        : const [];
    _artists = cacheValid
        ? _storage
              .readJsonList(LibraryCacheStore.keyLibraryArtists)
              .map(SpotifyArtist.fromJson)
              .toList()
        : const [];
    _albums = cacheValid
        ? _storage
              .readJsonList(LibraryCacheStore.keyLibraryAlbums)
              .map(SpotifyAlbum.fromJson)
              .toList()
        : const [];
    final rawLocal = _storage
        .readJsonList(LibraryCacheStore.keyLibraryLocalPlaylists)
        .map(SpotifyPlaylist.fromJson)
        .where(
          (p) => !p.id.endsWith('_liked') && !p.id.startsWith('backup_liked_'),
        )
        .map((p) {
          final stripped = _stripLegacyBackupPrefix(p.id);
          return stripped == p.id
              ? p
              : p.copyWith(id: stripped, uri: 'spotify:playlist:$stripped');
        });
    final dedupedLocal = <SpotifyPlaylist>[];
    for (final p in rawLocal) {
      final idx = dedupedLocal.indexWhere((e) => _isSamePlaylist(e, p));
      if (idx >= 0) {
        dedupedLocal[idx] = mergePlaylists(dedupedLocal[idx], p);
      } else {
        dedupedLocal.add(p);
      }
    }
    _localPlaylists = dedupedLocal;
    _rebuildPlaylists();
  }

  static String _stripLegacyBackupPrefix(String id) {
    if (!id.startsWith('backup_')) return id;
    final rest = id.substring('backup_'.length);
    final lastUnderscore = rest.lastIndexOf('_');
    if (lastUnderscore <= 0 || lastUnderscore + 1 >= rest.length) return id;
    return rest.substring(lastUnderscore + 1);
  }
}

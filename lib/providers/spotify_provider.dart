import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState;

import '../models/app_preferences.dart';
import '../models/artist.dart';
import '../models/catalog_page.dart';
import '../models/category.dart';
import '../models/device.dart';
import '../models/home_feed.dart';
import '../models/lyrics.dart';
import '../models/lyrics_query.dart';
import '../models/playlist.dart';
import '../models/podcast.dart';
import '../models/track.dart';
import '../models/user_profile.dart';
import '../models/watch_feed.dart';
import '../services/audio/track_rhythm.dart';
import '../services/cache/cache_location.dart';
import '../services/lyrics/community_lyrics.dart';
import '../services/lyrics/lyrics_resolver.dart';
import '../services/lyrics/lyrics_translation.dart';
import '../services/lyrics/smart_lyrics_cache.dart';
import '../services/spotify_api_service.dart';
import '../services/storage/library_cache_store.dart';

enum SearchResultType { tracks, artists, playlists, podcasts }

/// Allow only status and actionable error categories through to the UI.
/// Server text, headers, query parameters and exception messages stay out.
typedef HomeFailure = ({int? status, bool updateRequired});

HomeFailure _homeFailure(String source, Object error) {
  final apiError = error is SpotifyDataException ? error : null;
  final status = apiError?.statusCode;
  final update = apiError?.updateRequired ?? false;
  debugPrint(
    '[home] $source failed (${error.runtimeType}'
    '${status == null ? '' : ', HTTP $status'}${update ? ', stale query' : ''})',
  );
  return (status: status, updateRequired: update);
}

/// Remote content: home data, search, lyrics, and Spotify Connect devices.
class SpotifyProvider extends ChangeNotifier {
  static const Duration _searchDebounce = Duration(milliseconds: 300);

  final SpotifyApiService _api;
  final LibraryCacheStore _storage;

  SpotifyUser _user = SpotifyUser.guest;
  HomeFeed _home = HomeFeed.empty;
  List<SpotifyCategory> _categories = [];
  List<SpotifyDevice> _devices = [];
  SpotifyDevice? _activeDevice;
  bool _isLoadingHome = false;
  HomeFailure? _homeError;

  // Home filter chip: switching it only re-requests the home feed and leaves
  // user / categories / devices alone.
  String _homeFacet = '';
  bool _isLoadingFeed = false;
  int _feedGeneration = 0;
  Future<void>? _feedRequest;
  int _initialGeneration = 0;

  // Search
  Timer? _searchTimer;
  int _searchGeneration = 0;
  String _searchQuery = '';
  bool _isSearching = false;
  String? _searchError;
  final Map<SearchResultType, int> _searchNextOffsets = {};
  final Set<SearchResultType> _searchLoadingMore = {};
  final Map<SearchResultType, String> _searchPageErrors = {};
  List<SpotifyTrack> _searchTracks = [];
  List<SpotifyArtist> _searchArtists = [];
  List<SpotifyPlaylist> _searchPlaylists = [];
  List<PodcastShow> _searchPodcasts = [];
  List<String> _recentSearches = [];

  // Lyrics (cached by track ID: in memory + smart disk persistence, so a
  // restart does not re-request them)
  final LyricsResolver _lyrics;
  final SmartLyricsCache? _smartLyricsCache;
  final int Function() _lyricsCacheTtlDays;
  final DateTime Function() _now;

  /// When line-synced lyrics are in hand but word-synced (rich) lyrics are
  /// still being looked up in the background, wait at most this long before
  /// showing the line-synced ones. If rich lyrics (usually with translations)
  /// arrive before then, they are shown in one go instead of first showing
  /// the original text and adding translations and word timing later.
  final Duration _lyricsPreliminaryGrace;
  final Map<String, SpotifyLyrics> _lyricsCache = {};
  Future<void> _smartCacheInit = Future.value();
  static const Duration _periodicSweepInterval = Duration(hours: 6);
  DateTime? _lastSweepAt;

  /// Uncacheable results (a source hit a network error, `cacheable: false`)
  /// stay in memory only and are not written to disk: during this window,
  /// view rebuilds (e.g. Android going to the background and back) and the
  /// taskbar / car display reuse them directly, without flashing the loading
  /// skeleton or going back to the network. They expire automatically, and
  /// the failed sources are retried the next time lyrics are opened.
  static const Duration _ephemeralLyricsTtl = Duration(minutes: 10);
  static const int _maxMemoryLyrics = 40;
  final Map<String, ({SpotifyLyrics lyrics, DateTime expiresAt})>
  _ephemeralLyrics = {};
  final Map<String, Future<SpotifyLyrics>> _lyricsInFlight = {};
  int _lyricsGeneration = 0;

  /// Generation counter for per-track lyrics changes (background upgrade,
  /// refetch): only views showing that track reload, and upgrades finishing
  /// for other tracks do not interrupt the current view. See
  /// [lyricsGenerationFor].
  final Map<String, int> _trackLyricsGenerations = {};

  /// Incremented by [invalidateResolvedLyrics]: results of requests sent
  /// before then that have not returned yet are discarded and never cached.
  int _lyricsEpoch = 0;

  /// Incremented when a single track is invalidated (switching lyrics
  /// source, refetching): only that track's in-flight requests are
  /// discarded; other tracks (e.g. the next one being prefetched) complete
  /// and get cached as usual.
  final Map<String, int> _trackLyricsEpochs = {};
  final StreamController<String> _lyricsCached = StreamController.broadcast();

  /// Lyrics source picked manually per track on the lyrics page (persisted,
  /// most recent last); with no entry, the source is chosen automatically by
  /// priority.
  final Map<String, LyricsSource> _lyricsPins = {};
  static const int _maxLyricsPins = 2000;

  /// Probe results for each source in the "Lyrics source" list (reopening
  /// the same song does not re-request them).
  final Map<String, Future<SourceLyricsLookup>> _lyricsProbes = {};

  /// After dispose, async callbacks must not call notifyListeners.
  bool _disposed = false;

  /// On mobile, flush pending `lastPlayedAt` index changes to disk right away
  /// when going to the background / about to be reclaimed by the system.
  AppLifecycleListener? _lifecycle;

  /// When [lyrics] is null only Spotify's official lyrics are used (the
  /// default in tests); the app injects a merger that fills gaps from LRCLIB.
  /// When [_smartLyricsCache] is non-null, the default persistent lyrics cache
  /// with idle-based eviction is enabled.
  SpotifyProvider(
    this._api,
    this._storage, {
    LyricsResolver? lyrics,
    this._smartLyricsCache,
    int Function()? lyricsCacheTtlDays,
    DateTime Function()? now,
    this._lyricsPreliminaryGrace = Duration.zero,
  }) : _lyrics = lyrics ?? LyricsResolver(_api.getLyrics),
       _lyricsCacheTtlDays =
           lyricsCacheTtlDays ??
           (() => AppPreferences.defaultLyricsCacheTtlDays),
       _now = now ?? DateTime.now {
    _recentSearches = _storage.recentSearches;
    for (final e in _storage.lyricsSourcePins.entries) {
      final source = LyricsSource.byName(e.value);
      if (source != null) _lyricsPins[e.key] = source;
    }
    if (_smartLyricsCache != null) {
      _smartLyricsCache.attachSourceCaches(_lyrics.sourceDiskCaches);
      _smartCacheInit = _initSmartLyricsCache();
      try {
        _lifecycle = AppLifecycleListener(
          onInactive: _flushLyricsOnBackground,
          onHide: _flushLyricsOnBackground,
          onPause: _flushLyricsOnBackground,
          onDetach: _flushLyricsOnBackground,
          onStateChange: (state) {
            if (state == AppLifecycleState.inactive ||
                state == AppLifecycleState.hidden ||
                state == AppLifecycleState.paused ||
                state == AppLifecycleState.detached) {
              _flushLyricsOnBackground();
            }
          },
        );
      } catch (_) {
        // Pure Dart unit tests without an initialized WidgetsBinding skip
        // the lifecycle listener.
      }
    }
    loadInitialData();
  }

  void _flushLyricsOnBackground() {
    if (_disposed) return;
    unawaited(_smartLyricsCache?.flush());
  }

  SpotifyUser get user => _user;
  HomeFeed get home => _home;
  List<SpotifyCategory> get categories => _categories;
  List<SpotifyDevice> get devices => _devices;
  SpotifyDevice? get activeDevice => _activeDevice;
  bool get isLoadingHome => _isLoadingHome;

  /// Current home filter chip id (empty = all).
  String get homeFacet => _homeFacet;

  /// Home content is loading (first load or filter chip switch).
  bool get isLoadingFeed => _isLoadingHome || _isLoadingFeed;

  /// Only the recommendation request can set this. An empty feed is valid.
  HomeFailure? get homeError => _homeError;

  String get searchQuery => _searchQuery;
  bool get isSearching => _isSearching;
  String? get searchError => _searchError;
  bool get searchRequiresSignIn => _searchError != null && !_api.isConfigured;
  bool searchHasMore(SearchResultType type) =>
      _searchNextOffsets.containsKey(type);
  bool isLoadingMoreSearch(SearchResultType type) =>
      _searchLoadingMore.contains(type);
  String? searchPageError(SearchResultType type) => _searchPageErrors[type];
  List<SpotifyTrack> get searchTracks => _searchTracks;
  List<SpotifyArtist> get searchArtists => _searchArtists;
  List<SpotifyPlaylist> get searchPlaylists => _searchPlaylists;
  List<PodcastShow> get searchPodcasts => _searchPodcasts;
  List<String> get recentSearches => _recentSearches;

  /// Fetches a single track directly by `spotify:track:` URI or share link.
  Future<SpotifyTrack?> resolveTrackByUri(String uri) =>
      _api.getTrackByUri(uri);

  /// Loads home data (user, home sections, categories, devices). Call again
  /// after sign-in / sign-out.
  ///
  /// Secondary failures must not turn a successful empty feed into an error.
  Future<void> loadInitialData() async {
    final initialGeneration = ++_initialGeneration;
    _isLoadingHome = true;
    _homeError = null;
    final feedGeneration = ++_feedGeneration;
    _feedRequest = null;
    HomeFailure? error;
    notifyListeners();

    Future<T> guard<T>(String source, Future<T> request, T fallback) async {
      try {
        return await request;
      } catch (e) {
        final failure = _homeFailure(source, e);
        if (source == 'feed') error = failure;
        return fallback;
      }
    }

    final results = await Future.wait<Object>([
      guard('user', _api.getCurrentUser(), SpotifyUser.guest),
      guard('feed', _api.getHome(facet: _homeFacet), HomeFeed.empty),
      guard<List<SpotifyCategory>>(
        'categories',
        _api.getCategories(),
        const [],
      ),
      guard<List<SpotifyDevice>>('devices', _api.getDevices(), const []),
    ]);
    if (_disposed || initialGeneration != _initialGeneration) return;
    _user = results[0] as SpotifyUser;
    // The user switched filter chips during loading: that request's result
    // wins.
    if (feedGeneration == _feedGeneration) {
      _home = results[1] as HomeFeed;
      _homeError = error;
      if (error == null) _logFeedLoaded();
      _isLoadingFeed = false;
    }
    _categories = results[2] as List<SpotifyCategory>;
    _devices = results[3] as List<SpotifyDevice>;
    _activeDevice = _devices.isEmpty
        ? null
        : _devices.firstWhere((d) => d.isActive, orElse: () => _devices.first);

    _isLoadingHome = false;
    notifyListeners();
  }

  /// Switches the home filter chip ([facet] empty = all): only re-requests
  /// the home sections.
  ///
  /// With rapid taps, results of stale requests are discarded; on failure the
  /// old content is kept and the error goes into [homeError].
  Future<void> selectHomeFacet(String facet) {
    if (facet == _homeFacet) {
      if (_feedRequest != null) return _feedRequest!;
      if (!_home.isEmpty) return Future.value();
    }
    _homeFacet = facet;
    return _requestHome();
  }

  /// Keeps the current filter and refreshes only the home feed; repeated
  /// refreshes are merged until the in-flight request completes.
  Future<void> refreshHome() => _feedRequest ?? _requestHome();

  Future<void> _requestHome() {
    final generation = ++_feedGeneration;
    final facet = _homeFacet;
    _isLoadingFeed = true;
    _homeError = null;
    final completion = Completer<void>();
    _feedRequest = completion.future;
    notifyListeners();
    unawaited(_fetchHome(facet, generation).whenComplete(completion.complete));
    return completion.future;
  }

  Future<void> _fetchHome(String facet, int generation) async {
    HomeFeed? feed;
    HomeFailure? error;
    try {
      feed = await _api.getHome(facet: facet);
    } catch (e) {
      error = _homeFailure('refresh', e);
    }
    if (_disposed || generation != _feedGeneration) return;
    if (feed != null) {
      _home = feed;
      _logFeedLoaded();
    }
    _homeError = error;
    _feedRequest = null;
    _isLoadingFeed = false;
    notifyListeners();
  }

  void _logFeedLoaded() {
    debugPrint(
      '[home] loaded sections=${_home.sections.length} '
      'shortcuts=${_home.shortcuts.length}',
    );
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  /// Called while typing: 300ms debounce, and results of stale requests are
  /// discarded (so out-of-order responses do not overwrite newer ones).
  void performSearch(String query) {
    if (_disposed) return;
    _searchTimer?.cancel();
    _searchQuery = query;
    final generation = ++_searchGeneration;
    _searchTracks = [];
    _searchArtists = [];
    _searchPlaylists = [];
    _searchPodcasts = [];
    _searchNextOffsets.clear();
    _searchLoadingMore.clear();
    _searchPageErrors.clear();
    _searchError = null;
    _isSearching = query.trim().isNotEmpty;
    notifyListeners();
    if (!_isSearching) return;
    _searchTimer = Timer(_searchDebounce, () => _runSearch(query, generation));
  }

  Future<void> _runSearch(String query, int generation) async {
    SearchPage? results;
    String? error;
    try {
      results = await _api.searchPage(query);
    } catch (e) {
      error = e.toString();
    }

    if (_disposed || generation != _searchGeneration) return;
    if (results != null) _applySearchPage(results);
    _searchError = error;
    _isSearching = false;
    notifyListeners();
  }

  /// Retries only the failed first page; later pages of each type are still
  /// retried via [loadMoreSearch].
  Future<void> retrySearch() async {
    if (_disposed || _isSearching || _searchError == null) return;
    _isSearching = true;
    _searchError = null;
    final generation = ++_searchGeneration;
    notifyListeners();
    await _runSearch(_searchQuery, generation);
  }

  /// Each type pages independently; on failure, existing results and the
  /// cursor are kept and a retry fetches the same page.
  Future<void> loadMoreSearch(SearchResultType type) async {
    if (_disposed || _isSearching || _searchLoadingMore.contains(type)) return;
    final offset = _searchNextOffsets[type];
    if (offset == null) return;
    final generation = _searchGeneration;
    _searchLoadingMore.add(type);
    _searchPageErrors.remove(type);
    notifyListeners();
    SearchPage? page;
    String? error;
    try {
      page = await _api.searchPage(
        _searchQuery,
        offset: offset,
        type: type.name,
      );
    } catch (e) {
      error = e.toString();
    }
    if (_disposed || generation != _searchGeneration) return;
    if (page != null) _applySearchPage(page, type: type, offset: offset);
    if (error != null) _searchPageErrors[type] = error;
    _searchLoadingMore.remove(type);
    notifyListeners();
  }

  void _applySearchPage(
    SearchPage page, {
    SearchResultType? type,
    int offset = 0,
  }) {
    void updateOffset(SearchResultType type, int? nextOffset) {
      // The server offset counts raw items; it cannot be replaced by the
      // length of the deduplicated UI list.
      if (nextOffset != null && nextOffset > offset) {
        _searchNextOffsets[type] = nextOffset;
      } else {
        _searchNextOffsets.remove(type);
      }
    }

    if (type == null || type == SearchResultType.tracks) {
      _searchTracks = _mergeSearchResults(
        _searchTracks,
        page.tracks.items,
        (t) => t.id.isNotEmpty ? t.id : t.uri,
      );
      updateOffset(SearchResultType.tracks, page.tracks.nextOffset);
    }
    if (type == null || type == SearchResultType.artists) {
      _searchArtists = _mergeSearchResults(
        _searchArtists,
        page.artists.items,
        (a) => a.id.isNotEmpty ? a.id : a.uri,
      );
      updateOffset(SearchResultType.artists, page.artists.nextOffset);
    }
    if (type == null || type == SearchResultType.playlists) {
      _searchPlaylists = _mergeSearchResults(
        _searchPlaylists,
        page.playlists.items,
        (p) => p.id.isNotEmpty ? p.id : p.uri,
      );
      updateOffset(SearchResultType.playlists, page.playlists.nextOffset);
    }
    if (type == null || type == SearchResultType.podcasts) {
      _searchPodcasts = _mergeSearchResults(
        _searchPodcasts,
        page.podcasts.items,
        (p) => p.id.isNotEmpty ? p.id : p.uri,
      );
      updateOffset(SearchResultType.podcasts, page.podcasts.nextOffset);
    }
  }

  List<T> _mergeSearchResults<T>(
    List<T> current,
    List<T> incoming,
    String Function(T) idOf,
  ) {
    final seen = current.map(idOf).where((id) => id.isNotEmpty).toSet();
    return [
      ...current,
      for (final item in incoming)
        if (idOf(item).isEmpty || seen.add(idOf(item))) item,
    ];
  }

  /// Records history when the user confirms a search (Enter or tapping a
  /// result).
  void commitRecentSearch(String query) {
    final clean = query.trim();
    if (clean.isEmpty) return;
    _recentSearches = [
      clean,
      ..._recentSearches.where((q) => q != clean),
    ].take(20).toList();
    _storage.addRecentSearch(clean);
    notifyListeners();
  }

  void removeRecentSearch(String query) {
    _recentSearches = _recentSearches.where((q) => q != query).toList();
    _storage.removeRecentSearch(query);
    notifyListeners();
  }

  void clearRecentSearches() {
    _recentSearches = [];
    _storage.clearRecentSearches();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Lyrics
  // ---------------------------------------------------------------------------
  SpotifyLyrics? _liveEphemeral(String trackId) {
    final entry = _ephemeralLyrics[trackId];
    if (entry == null) return null;
    if (_now().isBefore(entry.expiresAt)) return entry.lyrics;
    _ephemeralLyrics.remove(trackId);
    return null;
  }

  SpotifyLyrics? cachedLyrics(String trackId) =>
      _lyricsCache[trackId] ?? _liveEphemeral(trackId);

  Future<LyricsTranslation?> fetchLyricsTranslation(
    LyricsQuery query,
    SpotifyLyrics lyrics,
    String target,
  ) => _lyrics.translate(query, lyrics, target);

  /// Sources that can be picked manually under "Lyrics source" on the lyrics
  /// page (in the priority order from settings).
  List<LyricsSource> get selectableLyricsSources => _lyrics.selectableSources;

  /// The lyrics source picked manually for this song; null means pick
  /// automatically by the priority in settings.
  LyricsSource? lyricsSourceFor(String trackId) => _lyricsPins[trackId];

  /// Probes only [source] for this song's lyrics, so the "Lyrics source" list
  /// can mark whether each source has them and whether they are word-synced
  /// or line-synced. Results are kept in memory per track and source; network
  /// errors are not recorded and are retried next time.
  Future<SourceLyricsLookup> probeLyricsSource(
    LyricsQuery query,
    LyricsSource source,
  ) {
    final key = '${_lyrics.configSignature}|${query.trackId}|${source.name}';
    final existing = _lyricsProbes[key];
    if (existing != null) return existing;
    final future = _lyrics.lookupSource(query, source);
    _lyricsProbes[key] = future;
    while (_lyricsProbes.length > 48) {
      _lyricsProbes.remove(_lyricsProbes.keys.first);
    }
    future.then((found) {
      if (found.networkError) _lyricsProbes.remove(key);
    }, onError: (_) => _lyricsProbes.remove(key));
    return future;
  }

  /// Switches and remembers this song's lyrics source ([source] null restores
  /// automatic): the displayed lyrics are replaced after re-resolving, and
  /// the next time the same song plays it still uses the source picked here.
  /// While switching, the old lyrics keep showing without flashing the
  /// loading skeleton.
  Future<SpotifyLyrics> setLyricsSource(
    LyricsQuery query,
    LyricsSource? source,
  ) async {
    final trackId = query.trackId;
    if (_lyricsPins[trackId] != source) {
      _lyricsPins.remove(trackId);
      if (source != null) _lyricsPins[trackId] = source;
      while (_lyricsPins.length > _maxLyricsPins) {
        _lyricsPins.remove(_lyricsPins.keys.first);
      }
      unawaited(
        _storage.setLyricsSourcePins({
          for (final e in _lyricsPins.entries) e.key: e.value.name,
        }),
      );
    }
    // Only invalidate this song's in-flight requests; when several sources
    // are tapped in a row, only the last result refreshes the view.
    final epoch = _lyricsEpoch;
    final trackEpoch = _bumpTrackLyricsEpoch(trackId);
    _ephemeralLyrics.remove(trackId);
    // Unless it is evicted from the memory cache, fetchLyrics would hit the
    // old lyrics directly; the view keeps showing the old lyrics until the
    // generation changes.
    _lyricsCache.remove(trackId);
    final lyrics = await fetchLyrics(query);
    if (!_isLyricsRequestCurrent(trackId, epoch, trackEpoch)) return lyrics;
    // The result is uncacheable (a source had a network error): still hand it
    // to the current view, and retry next time it opens.
    if (cachedLyrics(trackId) == null) _storeEphemeralLyrics(trackId, lyrics);
    _bumpTrackLyricsGeneration(trackId);
    notifyListeners();
    return lyrics;
  }

  /// Whether any track has a manually picked lyrics source (the settings
  /// page's "Clear lyrics cache" uses this to decide whether it is enabled).
  bool get hasLyricsSourcePins => _lyricsPins.isNotEmpty;

  /// Clears the lyrics source picked for every track (called on sign-out):
  /// those tracks go back to automatic selection by priority, and the lyrics
  /// on display are re-resolved. The records hold track IDs, which should not
  /// be left for the next person after switching accounts.
  void clearLyricsSourcePins() {
    if (_lyricsPins.isEmpty) return;
    final trackIds = _lyricsPins.keys.toList();
    _lyricsPins.clear();
    unawaited(_storage.setLyricsSourcePins(const {}));
    for (final trackId in trackIds) {
      _bumpTrackLyricsEpoch(trackId);
      _lyricsCache.remove(trackId);
      _ephemeralLyrics.remove(trackId);
      _bumpTrackLyricsGeneration(trackId);
    }
    if (!_disposed) notifyListeners();
  }

  /// Emits a track ID when that song's lyrics are fetched and cached
  /// (taskbar lyrics use this to fill in lyrics they could not get before).
  Stream<String> get lyricsCached => _lyricsCached.stream;

  /// Asynchronously loads the smart lyrics index at startup and cleans up
  /// idle expired cache entries (without blocking the first frame).
  Future<void> _initSmartLyricsCache() async {
    final smart = _smartLyricsCache;
    if (smart == null || _disposed) return;
    try {
      await smart.initialize();
      if (_disposed) return;
      _lastSweepAt = _now();
      await smart.sweepExpired(
        ttlDays: _lyricsCacheTtlDays(),
        extraSourceCaches: _lyrics.sourceDiskCaches,
      );
      if (!_disposed) notifyListeners();
    } catch (_) {}
  }

  /// Waits for the smart lyrics cache to initialize and the startup expiry
  /// scan to finish (for tests and diagnostics).
  Future<void> get smartCacheReady => _smartCacheInit;

  /// Records that a track started playing: refreshes `lastPlayedAt` in the
  /// smart lyrics cache and periodically triggers background expiry cleanup.
  void recordTrackPlayed(String trackId) {
    final id = trackId.trim();
    if (_disposed || id.isEmpty) return;
    _smartLyricsCache?.touch(id);
    _maybeSchedulePeriodicSweep();
  }

  /// Flushes pending `lastPlayedAt` index changes to disk immediately (call
  /// before exiting the app or before verifying in tests).
  Future<void> flushLyricsCache() =>
      _smartLyricsCache?.flush() ?? Future.value();

  /// Scans for and deletes lyrics cache entries past the idle limit
  /// (including resolved and source caches); returns a cleanup summary.
  Future<SmartLyricsSweepResult> sweepExpiredLyricsCache() async {
    final smart = _smartLyricsCache;
    if (_disposed || smart == null) return const SmartLyricsSweepResult();
    _lastSweepAt = _now();
    final result = await smart.sweepExpired(
      ttlDays: _lyricsCacheTtlDays(),
      extraSourceCaches: _lyrics.sourceDiskCaches,
    );
    if (result.evictedTrackIds.isNotEmpty) {
      for (final id in result.evictedTrackIds) {
        _lyricsCache.remove(id);
        _ephemeralLyrics.remove(id);
      }
    }
    if (!_disposed) notifyListeners();
    return result;
  }

  void _maybeSchedulePeriodicSweep() {
    if (_smartLyricsCache == null || _disposed) return;
    final now = _now();
    final last = _lastSweepAt;
    if (last != null && now.difference(last) < _periodicSweepInterval) return;
    _lastSweepAt = now;
    unawaited(sweepExpiredLyricsCache());
  }

  /// Number of tracks with cached lyrics (union of the memory and smart
  /// persistent caches, shown in the settings page's "Lyrics" and "Privacy"
  /// groups).
  int get cachedLyricsCount {
    final diskIds = _smartLyricsCache?.cachedTrackIds;
    if (diskIds == null || diskIds.isEmpty) return _lyricsCache.length;
    if (_lyricsCache.isEmpty) return diskIds.length;
    var count = diskIds.length;
    for (final id in _lyricsCache.keys) {
      if (!diskIds.contains(id)) count++;
    }
    return count;
  }

  /// Incremented when the whole lyrics cache is cleared / invalidated
  /// (affects every track).
  int get lyricsGeneration => _lyricsGeneration;

  /// Lyrics generation for [trackId]: changes on a global invalidation
  /// ([lyricsGeneration]) or when this track is upgraded / refetched in the
  /// background; upgrades of other tracks do not affect it. Both parts only
  /// ever increase, so an unchanged sum means neither changed. Lyrics views
  /// reload based on this.
  int lyricsGenerationFor(String trackId) =>
      _lyricsGeneration + (_trackLyricsGenerations[trackId] ?? 0);

  void _bumpTrackLyricsGeneration(String trackId) {
    _trackLyricsGenerations[trackId] =
        (_trackLyricsGenerations[trackId] ?? 0) + 1;
  }

  /// Invalidates in-flight lyrics requests for [trackId] (other tracks are
  /// unaffected) and returns the new per-track epoch.
  int _bumpTrackLyricsEpoch(String trackId) {
    final next = (_trackLyricsEpochs[trackId] ?? 0) + 1;
    _trackLyricsEpochs[trackId] = next;
    _lyricsInFlight.remove(trackId);
    return next;
  }

  /// A result may be cached and delivered to views only if neither the global
  /// nor the per-track epoch recorded when the request was sent has changed.
  bool _isLyricsRequestCurrent(String trackId, int epoch, int trackEpoch) =>
      !_disposed &&
      epoch == _lyricsEpoch &&
      trackEpoch == (_trackLyricsEpochs[trackId] ?? 0);

  /// Clears the lyrics cache (including the smart persistent cache and the
  /// AMLL / LRCLIB / QQ / NetEase local caches): open lyrics views re-request
  /// accordingly. The lyrics source picked for each track is cleared as well
  /// (the records hold track IDs, which users expect to be deleted along with
  /// other lyrics traces).
  Future<CacheResult> clearLyricsCache({
    Future<CacheResult> Function()? clearDisk,
  }) async {
    _lyricsEpoch++;
    _lyricsCache.clear();
    _ephemeralLyrics.clear();
    _lyricsInFlight.clear();
    _lyricsProbes.clear();
    if (_lyricsPins.isNotEmpty) {
      _lyricsPins.clear();
      unawaited(_storage.setLyricsSourcePins(const {}));
    }
    _lyrics.amllTtml?.clearNegativeCache();
    _lyrics.fallback?.clearCandidates();
    final smartCache = _smartLyricsCache;
    smartCache?.invalidateBeforeClear();
    _lyricsGeneration++;

    final cache = _lyrics.fallback?.cache;
    final result = cache != null
        ? await cache.clear(clearFiles: clearDisk)
        : await clearDisk?.call() ?? CacheResult();
    final cleared = {?cache};
    final clearedPaths = <String>{if (cache != null) cache.directory.path};

    if (smartCache != null) {
      final sameDirAsCleared =
          clearDisk != null || clearedPaths.contains(smartCache.directory.path);
      if (sameDirAsCleared) {
        smartCache.resetInMemoryAfterExternalClear();
      } else {
        result.add(await smartCache.clear());
        clearedPaths.add(smartCache.directory.path);
      }
    }
    final amllCache = _lyrics.amllTtml?.cache;
    if (amllCache != null && cleared.add(amllCache)) {
      if (clearDisk != null ||
          clearedPaths.contains(amllCache.directory.path)) {
        amllCache.generation++;
      } else {
        result.add(await amllCache.clear());
        clearedPaths.add(amllCache.directory.path);
      }
    }
    for (final source in _lyrics.translationSources) {
      final translationCache = source.cache;
      if (translationCache != null && cleared.add(translationCache)) {
        if (clearDisk != null ||
            clearedPaths.contains(translationCache.directory.path)) {
          translationCache.generation++;
        } else {
          result.add(await translationCache.clear());
          clearedPaths.add(translationCache.directory.path);
        }
      }
    }
    if (!_disposed) notifyListeners();
    return result;
  }

  /// Invalidates resolved lyrics in memory (including in-flight requests)
  /// while keeping the LRCLIB / QQ / NetEase local caches. Called when
  /// "Bilingual lyrics" is turned on or the rich-lyrics policy changes, so
  /// open lyrics views re-resolve.
  void invalidateResolvedLyrics() {
    _lyricsEpoch++;
    _lyricsCache.clear();
    _ephemeralLyrics.clear();
    _lyricsInFlight.clear();
    _lyricsProbes.clear();
    _lyricsGeneration++;
    if (!_disposed) notifyListeners();
  }

  /// Refetches a song's lyrics: drops the memory, smart persistent, and
  /// source-local caches and looks them up again (for when the wrong
  /// language / version was picked).
  Future<SpotifyLyrics> refetchLyrics(LyricsQuery query) async {
    // Only invalidate this song's in-flight requests; other tracks carry on.
    _bumpTrackLyricsEpoch(query.trackId);
    _lyricsCache.remove(query.trackId);
    _ephemeralLyrics.remove(query.trackId);
    _lyricsProbes.removeWhere((key, _) => key.contains('|${query.trackId}|'));
    _bumpTrackLyricsGeneration(query.trackId);
    await _smartLyricsCache?.remove(
      query.trackId,
      evictSourceCaches: true,
      extraSourceCaches: _lyrics.sourceDiskCaches,
    );
    await _lyrics.forget(query);
    final lyrics = fetchLyrics(query);
    if (!_disposed) notifyListeners();
    return lyrics;
  }

  void _storeLyricsCache(String trackId, SpotifyLyrics lyrics) {
    _ephemeralLyrics.remove(trackId);
    // Delete then re-insert so a hit moves to the newest position; keep only
    // the latest 40 songs so it never grows unbounded over long sessions.
    _lyricsCache.remove(trackId);
    _lyricsCache[trackId] = lyrics;
    while (_lyricsCache.length > _maxMemoryLyrics) {
      _lyricsCache.remove(_lyricsCache.keys.first);
    }
  }

  void _storeEphemeralLyrics(String trackId, SpotifyLyrics lyrics) {
    _lyricsCache.remove(trackId);
    _ephemeralLyrics.remove(trackId);
    _ephemeralLyrics[trackId] = (
      lyrics: lyrics,
      expiresAt: _now().add(_ephemeralLyricsTtl),
    );
    while (_ephemeralLyrics.length > _maxMemoryLyrics) {
      _ephemeralLyrics.remove(_ephemeralLyrics.keys.first);
    }
  }

  /// Spotify's beat analysis of [trackId] for the lyrics background rhythm,
  /// cached for the last 16 tracks; null when Spotify has none or it can't
  /// be fetched. After three failed requests in a row it stops asking for
  /// the rest of the session.
  Future<TrackRhythm?> trackRhythm(String trackId) {
    final cached = _trackRhythms[trackId];
    if (cached != null) return cached;
    if (_trackRhythmFailures >= 3 || !_api.isConfigured) {
      return Future.value();
    }
    final future = _loadTrackRhythm(trackId);
    _trackRhythms[trackId] = future;
    while (_trackRhythms.length > 16) {
      _trackRhythms.remove(_trackRhythms.keys.first);
    }
    return future;
  }

  final Map<String, Future<TrackRhythm?>> _trackRhythms = {};
  int _trackRhythmFailures = 0;

  Future<TrackRhythm?> _loadTrackRhythm(String trackId) async {
    try {
      final bytes = await _api.getAudioAnalysis(trackId);
      _trackRhythmFailures = 0;
      if (bytes == null) return null;
      return await compute(TrackRhythm.parseBytes, bytes);
    } catch (e) {
      _trackRhythmFailures++;
      debugPrint('[rhythm] 节拍分析获取失败：$e');
      return null;
    }
  }

  /// Fetches lyrics (in the order memory cache -> smart persistent disk
  /// cache -> [LyricsResolver]): a cache hit returns with zero network
  /// requests, and concurrent requests share the same Future.
  ///
  /// With "Prefer rich synced lyrics" on and fast line-synced lyrics hit
  /// first, those are returned immediately as the first frame and written to
  /// the memory cache, while the background keeps upgrading from rich synced
  /// sources. When an upgrade hits, the memory and disk caches are updated,
  /// [lyricsGeneration] is incremented, and views are notified to switch
  /// smoothly.
  Future<SpotifyLyrics> fetchLyrics(LyricsQuery query) {
    final trackId = query.trackId;
    final cached = cachedLyrics(trackId);
    if (cached != null) {
      _smartLyricsCache?.touch(trackId);
      _maybeSchedulePeriodicSweep();
      return Future.value(cached);
    }

    final existing = _lyricsInFlight[trackId];
    if (existing != null) return existing;

    final epoch = _lyricsEpoch;
    final trackEpoch = _trackLyricsEpochs[trackId] ?? 0;
    final firstResult = Completer<SpotifyLyrics>();
    _lyricsInFlight[trackId] = firstResult.future;

    unawaited(
      _fetchAndCacheLyrics(
        query,
        epoch: epoch,
        trackEpoch: trackEpoch,
        firstResult: firstResult,
      ).whenComplete(() {
        if (identical(_lyricsInFlight[trackId], firstResult.future)) {
          _lyricsInFlight.remove(trackId);
        }
      }),
    );

    return firstResult.future;
  }

  /// The resolver config signature plus the source picked for this song: after
  /// switching sources, old persisted results no longer hit.
  String _signatureFor(String trackId) {
    final pin = _lyricsPins[trackId];
    final base = _lyrics.configSignature;
    return pin == null ? base : '$base|pin:${pin.name}';
  }

  Future<void> _fetchAndCacheLyrics(
    LyricsQuery query, {
    required int epoch,
    required int trackEpoch,
    required Completer<SpotifyLyrics> firstResult,
  }) async {
    final trackId = query.trackId;
    final smart = _smartLyricsCache;
    bool stale() => !_isLyricsRequestCurrent(trackId, epoch, trackEpoch);
    SpotifyLyrics? preliminary;
    SpotifyLyrics? pendingPreliminary;
    Timer? preliminaryTimer;

    void deliverPreliminary() {
      final fast = pendingPreliminary;
      if (fast == null || stale() || firstResult.isCompleted) {
        return;
      }
      preliminary = fast;
      _storeLyricsCache(trackId, fast);
      _lyricsCached.add(trackId);
      firstResult.complete(fast);
    }

    try {
      final pin = _lyricsPins[trackId];
      final signature = _signatureFor(trackId);
      if (smart != null) {
        final diskHit = await smart.read(
          trackId,
          expectedConfigSignature: signature,
          ttlDays: _lyricsCacheTtlDays(),
          extraSourceCaches: _lyrics.sourceDiskCaches,
        );
        if (stale()) {
          if (!firstResult.isCompleted) {
            firstResult.complete(diskHit ?? const SpotifyLyrics(lines: []));
          }
          return;
        }
        if (diskHit != null) {
          _storeLyricsCache(trackId, diskHit);
          _lyricsCached.add(trackId);
          _maybeSchedulePeriodicSweep();
          if (!firstResult.isCompleted) {
            firstResult.complete(diskHit);
          }
          return;
        }
      }

      final smartGen = smart?.generation;
      final trackGen = smart?.trackGeneration(trackId);
      final resolved = await _lyrics.resolve(
        query,
        preferred: pin,
        onPreliminary: (fast) {
          pendingPreliminary = fast;
          if (_lyricsPreliminaryGrace <= Duration.zero) {
            deliverPreliminary();
          } else {
            preliminaryTimer = Timer(
              _lyricsPreliminaryGrace,
              deliverPreliminary,
            );
          }
        },
      );
      preliminaryTimer?.cancel();

      if (stale()) {
        if (!firstResult.isCompleted) {
          firstResult.complete(resolved.lyrics);
        }
        return;
      }

      Future<bool> persistIfAllowed() async {
        if (smart == null || signature != _signatureFor(trackId)) return false;
        // Persisting only speeds up the next open: no disk error may turn
        // already resolved lyrics into "no lyrics".
        try {
          final prevCount = smart.countSync;
          await smart.write(
            query,
            resolved.lyrics,
            configSignature: signature,
            sourceKeys: _lyrics.sourceCacheKeys(query),
            expectedGeneration: smartGen,
            expectedTrackGeneration: trackGen,
            extraSourceCaches: _lyrics.sourceDiskCaches,
          );
          return smart.countSync != prevCount;
        } catch (_) {
          return false;
        }
      }

      if (preliminary == null) {
        if (resolved.cacheable) {
          _storeLyricsCache(trackId, resolved.lyrics);
          final countChanged = await persistIfAllowed();
          if (!stale()) {
            _lyricsCached.add(trackId);
            if (countChanged) notifyListeners();
          }
        } else {
          // Not persisted, but kept in memory for a while so view rebuilds
          // do not hit the network again.
          _storeEphemeralLyrics(trackId, resolved.lyrics);
        }
        if (!firstResult.isCompleted) {
          firstResult.complete(resolved.lyrics);
        }
        return;
      }

      // The fast line-synced first frame was already delivered: once the
      // background rich-sync / translation upgrade finishes, notify the
      // views, taskbar, and car display.
      if (resolved.cacheable) {
        _storeLyricsCache(trackId, resolved.lyrics);
        final countChanged = await persistIfAllowed();
        if (stale()) return;
        if (!identical(resolved.lyrics, preliminary)) {
          _lyricsCached.add(trackId);
          _bumpTrackLyricsGeneration(trackId);
          notifyListeners();
        } else if (countChanged) {
          notifyListeners();
        }
      } else {
        // A rich source hit a network error in the background: do not
        // persist; store it in the time-limited memory cache instead
        // (overwriting the first frame) and retry next time after it
        // expires. Upgrades / translations obtained this round are still
        // delivered to active views, the taskbar, and the car display.
        _storeEphemeralLyrics(trackId, resolved.lyrics);
        if (!identical(resolved.lyrics, preliminary)) {
          _lyricsCached.add(trackId);
          _bumpTrackLyricsGeneration(trackId);
          notifyListeners();
        }
      }
    } catch (_) {
      preliminaryTimer?.cancel();
      deliverPreliminary();
      if (!firstResult.isCompleted) {
        firstResult.complete(const SpotifyLyrics(lines: []));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Official discovery feed entry points (Watch Feed)
  // ---------------------------------------------------------------------------

  /// "Discover something new" on the search page; null means not loaded or
  /// the server has no such section.
  WatchFeedShelf? _discoverShelf;
  bool _discoverLoading = false;
  bool _discoverLoaded = false;

  /// Entry point seeded by an artist's top tracks (`Explore <artist>`),
  /// cached by artist id (null is cached too when there is no content).
  final Map<String, WatchFeedShelf?> _seedShelves = {};
  final Set<String> _seedLoading = {};

  WatchFeedShelf? get discoverShelf => _discoverShelf;
  bool get isDiscoverShelfLoading => _discoverLoading;

  WatchFeedShelf? seedShelfFor(String artistId) => _seedShelves[artistId];
  bool isSeedShelfLoading(String artistId) => _seedLoading.contains(artistId);

  /// Loads the search page entry point. Idempotent; failure is treated as
  /// "no such section" (the whole entry is hidden without bothering the
  /// user).
  Future<void> loadDiscoverShelf({bool force = false}) async {
    if (_disposed || _discoverLoading || (_discoverLoaded && !force)) return;
    if (!_api.isConfigured) return;
    _discoverLoading = true;
    notifyListeners();
    WatchFeedShelf? shelf;
    try {
      shelf = await _api.watchFeed.fetchBrowseShelf();
      debugPrint('[watch-feed] 搜索页入口：${shelf?.entries.length ?? 0} 张卡片');
    } catch (e) {
      debugPrint('[watch-feed] 搜索页入口加载失败：$e');
    }
    if (_disposed) return;
    _discoverShelf = shelf;
    _discoverLoading = false;
    _discoverLoaded = true;
    notifyListeners();
  }

  /// Loads the artist page entry point: uses the artist's top track as the
  /// seed for a discovery-from-seed request. Idempotent; failure caches null.
  Future<void> loadArtistSeedShelf(String artistId) async {
    if (_disposed ||
        _seedShelves.containsKey(artistId) ||
        _seedLoading.contains(artistId) ||
        !_api.isConfigured) {
      return;
    }
    _seedLoading.add(artistId);
    notifyListeners();
    WatchFeedShelf? shelf;
    try {
      final top = await _api.getArtistTopTracks(artistId);
      final seed = top.where((t) => t.uri.startsWith('spotify:track:'));
      if (seed.isNotEmpty) {
        shelf = await _api.watchFeed.fetchSeedShelf(
          trackUri: seed.first.uri,
          creatorUri: 'spotify:artist:$artistId',
        );
      }
    } catch (e) {
      debugPrint('[watch-feed] 艺人页入口加载失败：$e');
    }
    if (_disposed) return;
    _seedLoading.remove(artistId);
    _seedShelves[artistId] = shelf;
    notifyListeners();
  }

  /// First page of the desktop entity feed (the entry button in the action
  /// row of artist / album / playlist pages uses it to decide whether to show
  /// and to get thumbnails, and reuses it when opened). Cached by feed URI;
  /// failure or no content caches null (no entry shown).
  final Map<String, WatchFeedEntityPage?> _entityFeeds = {};
  final Set<String> _entityFeedLoading = {};

  WatchFeedEntityPage? entityFeedFor(String feedUri) => _entityFeeds[feedUri];

  Future<void> loadEntityFeed(String feedUri) async {
    if (_disposed ||
        _entityFeeds.containsKey(feedUri) ||
        _entityFeedLoading.contains(feedUri) ||
        !_api.isConfigured) {
      return;
    }
    _entityFeedLoading.add(feedUri);
    WatchFeedEntityPage? page;
    try {
      page = await _api.watchFeed.fetchEntityFeed(feedUri);
      if (page.items.isEmpty) page = null;
    } catch (e) {
      debugPrint('[watch-feed] 实体入口加载失败：$e');
    }
    if (_disposed) return;
    _entityFeedLoading.remove(feedUri);
    _entityFeeds[feedUri] = page;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Devices
  // ---------------------------------------------------------------------------
  void setActiveDevice(SpotifyDevice device) {
    _activeDevice = device;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _lifecycle?.dispose();
    _lifecycle = null;
    _searchTimer?.cancel();
    _smartLyricsCache?.cancelPendingFlush();
    unawaited(_lyricsCached.close());
    super.dispose();
  }
}

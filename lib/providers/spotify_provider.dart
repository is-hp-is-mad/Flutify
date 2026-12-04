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
import '../models/track.dart';
import '../models/user_profile.dart';
import '../models/watch_feed.dart';
import '../services/lyrics/community_lyrics.dart';
import '../services/lyrics/lyrics_resolver.dart';
import '../services/lyrics/lyrics_translation.dart';
import '../services/lyrics/smart_lyrics_cache.dart';
import '../services/cache/cache_location.dart';
import '../services/spotify_api_service.dart';
import '../services/storage/library_cache_store.dart';

enum SearchResultType { tracks, artists, playlists }

/// 远端内容：主页数据、搜索、歌词与 Spotify Connect 设备。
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
  String? _homeError;

  // 主页筛选标签：切换时只重新请求主页，不动用户 / 分类 / 设备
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
  List<String> _recentSearches = [];

  // Lyrics（按曲目 ID 缓存：内存 + 智能磁盘持久化，避免重启后重复请求）
  final LyricsResolver _lyrics;
  final SmartLyricsCache? _smartLyricsCache;
  final int Function() _lyricsCacheTtlDays;
  final DateTime Function() _now;

  /// 先拿到逐行歌词、仍在后台找逐字富歌词时，最多等这么久再先显示逐行：
  /// 富歌词（多半带译文）在此之前到达就一次显示，不再先出原文、后补译文与逐字。
  final Duration _lyricsPreliminaryGrace;
  final Map<String, SpotifyLyrics> _lyricsCache = {};
  Future<void> _smartCacheInit = Future.value();
  static const Duration _periodicSweepInterval = Duration(hours: 6);
  DateTime? _lastSweepAt;

  /// 不可缓存结果（某来源遇网络错误，`cacheable: false`）只留在内存、不落盘：
  /// 在这段时间内视图重建（如安卓切后台再回来）、任务栏 / 车机直接复用，不闪加载骨架、
  /// 不重复联网；过期后自动失效，下次打开再重试失败的来源。
  static const Duration _ephemeralLyricsTtl = Duration(minutes: 10);
  static const int _maxMemoryLyrics = 40;
  final Map<String, ({SpotifyLyrics lyrics, DateTime expiresAt})>
  _ephemeralLyrics = {};
  final Map<String, Future<SpotifyLyrics>> _lyricsInFlight = {};
  int _lyricsGeneration = 0;

  /// 单曲歌词变化（后台升级、重新获取）的代数：只让正在显示该曲目的视图重新加载，
  /// 别的曲目升级完成不会打断当前视图。见 [lyricsGenerationFor]。
  final Map<String, int> _trackLyricsGenerations = {};

  /// [invalidateResolvedLyrics] 时递增：在那之前发出、还没返回的请求结果作废，不再写入缓存。
  int _lyricsEpoch = 0;

  /// 单曲作废（切换歌词来源、重新获取）时递增：只作废这首歌进行中的请求，
  /// 别的曲目（如预取中的下一首）照常完成、照常写缓存。
  final Map<String, int> _trackLyricsEpochs = {};
  final StreamController<String> _lyricsCached = StreamController.broadcast();

  /// 各曲目在歌词页手动选定的歌词来源（持久化，最近选的排在后面）；没有条目即按优先级自动选。
  final Map<String, LyricsSource> _lyricsPins = {};
  static const int _maxLyricsPins = 2000;

  /// 「歌词来源」列表里各来源的试查结果（同一首歌重复打开不重复请求）。
  final Map<String, Future<SourceLyricsLookup>> _lyricsProbes = {};

  /// dispose 之后异步回调不得再 notifyListeners。
  bool _disposed = false;

  /// 移动端切后台 / 即将被系统回收时立刻刷盘挂起的 `lastPlayedAt` 索引变更。
  AppLifecycleListener? _lifecycle;

  /// [lyrics] 为空时只用 Spotify 官方歌词（测试默认）；App 里注入带 LRCLIB 补全的合并器。
  /// [smartLyricsCache] 非空时启用默认持久歌词缓存与闲置自动淘汰。
  SpotifyProvider(
    this._api,
    this._storage, {
    LyricsResolver? lyrics,
    SmartLyricsCache? smartLyricsCache,
    int Function()? lyricsCacheTtlDays,
    DateTime Function()? now,
    Duration lyricsPreliminaryGrace = Duration.zero,
  }) : _lyrics = lyrics ?? LyricsResolver(_api.getLyrics),
       _lyricsPreliminaryGrace = lyricsPreliminaryGrace,
       _smartLyricsCache = smartLyricsCache,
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
        // 纯 Dart 单元测试未初始化 WidgetsBinding 时跳过生命周期监听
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

  /// 当前主页筛选标签 id（空 = 全部）。
  String get homeFacet => _homeFacet;

  /// 主页内容加载中（首次加载或切换筛选标签）。
  bool get isLoadingFeed => _isLoadingHome || _isLoadingFeed;

  /// 主页数据加载失败的说明（简体中文）；成功或未登录为 null。
  /// 未登录时各列表为空且不算错误，UI 应展示登录引导而不是错误。
  String? get homeError => _homeError;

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
  List<String> get recentSearches => _recentSearches;

  /// 按 `spotify:track:` URI 或分享链接直接获取单曲。
  Future<SpotifyTrack?> resolveTrackByUri(String uri) => _api.getTrackByUri(uri);

  /// 加载主页数据（用户、主页分区、分类、设备）。登录 / 登出后应再次调用。
  ///
  /// 四个请求互不依赖，并行发出；任意一个失败只影响自己的那部分数据，
  /// 失败原因记入 [homeError]（取第一条）。
  Future<void> loadInitialData() async {
    final initialGeneration = ++_initialGeneration;
    _isLoadingHome = true;
    _homeError = null;
    final feedGeneration = ++_feedGeneration;
    _feedRequest = null;
    String? error;
    notifyListeners();

    Future<T> guard<T>(Future<T> request, T fallback) async {
      try {
        return await request;
      } catch (e) {
        error ??= e is SpotifyDataException ? e.toString() : '加载失败：$e';
        return fallback;
      }
    }

    final results = await Future.wait<Object>([
      guard<SpotifyUser>(_api.getCurrentUser(), SpotifyUser.guest),
      guard<HomeFeed>(_api.getHome(facet: _homeFacet), HomeFeed.empty),
      guard<List<SpotifyCategory>>(_api.getCategories(), const []),
      guard<List<SpotifyDevice>>(_api.getDevices(), const []),
    ]);
    if (_disposed || initialGeneration != _initialGeneration) return;
    _user = results[0] as SpotifyUser;
    // 加载期间用户已切换筛选标签：以那次请求的结果为准
    if (feedGeneration == _feedGeneration) {
      _home = results[1] as HomeFeed;
      _homeError = error;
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

  /// 切换主页筛选标签（[facet] 为空 = 全部）：只重新请求主页分区。
  ///
  /// 连续点击时丢弃过期请求的结果；失败时保留旧内容并记入 [homeError]。
  Future<void> selectHomeFacet(String facet) {
    if (facet == _homeFacet) {
      if (_feedRequest != null) return _feedRequest!;
      if (!_home.isEmpty) return Future.value();
    }
    _homeFacet = facet;
    return _requestHome();
  }

  /// 保留当前筛选，仅刷新主页；同一次请求完成前合并重复刷新。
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
    String? error;
    try {
      feed = await _api.getHome(facet: facet);
    } catch (e) {
      error = e is SpotifyDataException ? e.toString() : '加载失败：$e';
    }
    if (_disposed || generation != _feedGeneration) return;
    if (feed != null) _home = feed;
    _homeError = error;
    _feedRequest = null;
    _isLoadingFeed = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  /// 输入时调用：300ms 防抖，并丢弃过期请求的返回结果（避免乱序覆盖）。
  void performSearch(String query) {
    if (_disposed) return;
    _searchTimer?.cancel();
    _searchQuery = query;
    final generation = ++_searchGeneration;
    _searchTracks = [];
    _searchArtists = [];
    _searchPlaylists = [];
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

  /// 只重试失败的首屏；各类型后续页仍通过 [loadMoreSearch] 重试。
  Future<void> retrySearch() async {
    if (_disposed || _isSearching || _searchError == null) return;
    _isSearching = true;
    _searchError = null;
    final generation = ++_searchGeneration;
    notifyListeners();
    await _runSearch(_searchQuery, generation);
  }

  /// 各类型独立分页；失败保留已有结果与游标，重试仍取同一页。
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
      // 服务端偏移量按原始条目计数，不能用去重后的 UI 列表长度代替。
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

  /// 用户确认搜索（回车或点击结果）时记录历史。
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

  /// 歌词页「歌词来源」里可以手动选的来源（按设置里的优先级）。
  List<LyricsSource> get selectableLyricsSources => _lyrics.selectableSources;

  /// 这首歌手动选定的歌词来源；null 即按设置里的优先级自动选。
  LyricsSource? lyricsSourceFor(String trackId) => _lyricsPins[trackId];

  /// 只向 [source] 试查这首歌的歌词，供「歌词来源」列表标出各来源有没有、是逐字还是逐行。
  /// 结果按曲目与来源记在内存里；网络错误不记，下次打开重试。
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

  /// 切换并记住这首歌的歌词来源（[source] 为 null 恢复自动）：重新解析后替换显示中的歌词，
  /// 下次播放同一首歌仍用这里选的来源。切换期间旧歌词照常显示，不闪加载骨架。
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
    // 只作废这首歌进行中的请求；连点几个来源时也只让最后一次的结果刷新视图
    final epoch = _lyricsEpoch;
    final trackEpoch = _bumpTrackLyricsEpoch(trackId);
    _ephemeralLyrics.remove(trackId);
    // 不移出内存缓存的话 fetchLyrics 会直接命中旧歌词；视图在代数变化前一直显示旧歌词
    _lyricsCache.remove(trackId);
    final lyrics = await fetchLyrics(query);
    if (!_isLyricsRequestCurrent(trackId, epoch, trackEpoch)) return lyrics;
    // 结果不可缓存（某来源网络错误）：仍交给当前视图显示，下次打开重试
    if (cachedLyrics(trackId) == null) _storeEphemeralLyrics(trackId, lyrics);
    _bumpTrackLyricsGeneration(trackId);
    notifyListeners();
    return lyrics;
  }

  /// 是否有曲目手动选定了歌词来源（设置页「清除歌词缓存」据此决定是否可点）。
  bool get hasLyricsSourcePins => _lyricsPins.isNotEmpty;

  /// 清除所有曲目选定的歌词来源（登出时调用）：这些曲目回到按优先级自动选择，
  /// 正在显示的歌词随之重新解析。选定记录里是曲目 ID，换账号后不该留给下一个人。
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

  /// 某首歌的歌词取到并写入缓存时发出曲目 ID（任务栏歌词据此补上之前没取到的歌词）。
  Stream<String> get lyricsCached => _lyricsCached.stream;

  /// 启动时异步加载智能歌词索引并清理闲置过期缓存（不阻塞启动首帧）。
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

  /// 等待智能歌词缓存初始化与启动过期扫描完成（供测试与诊断使用）。
  Future<void> get smartCacheReady => _smartCacheInit;

  /// 记录曲目开始播放：刷新智能歌词缓存的 `lastPlayedAt`，并按周期触发后台过期清理。
  void recordTrackPlayed(String trackId) {
    final id = trackId.trim();
    if (_disposed || id.isEmpty) return;
    _smartLyricsCache?.touch(id);
    _maybeSchedulePeriodicSweep();
  }

  /// 立即将挂起的 `lastPlayedAt` 索引变更刷盘（退出应用或测试验证前调用）。
  Future<void> flushLyricsCache() =>
      _smartLyricsCache?.flush() ?? Future.value();

  /// 扫描并删除超过闲置期限的歌词缓存（含已解析与来源缓存），返回清理摘要。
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

  /// 已缓存歌词的曲目数（内存与智能持久缓存并集，供设置页「歌词」与「隐私」分组展示）。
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

  /// 歌词缓存整体被清空 / 作废时递增（影响所有曲目）。
  int get lyricsGeneration => _lyricsGeneration;

  /// [trackId] 的歌词代数：整体作废（[lyricsGeneration]）或该曲目后台升级 / 重新获取时变化，
  /// 其他曲目的升级不影响。两部分都只增不减，和不变即两者都没变。歌词视图据此重新加载。
  int lyricsGenerationFor(String trackId) =>
      _lyricsGeneration + (_trackLyricsGenerations[trackId] ?? 0);

  void _bumpTrackLyricsGeneration(String trackId) {
    _trackLyricsGenerations[trackId] =
        (_trackLyricsGenerations[trackId] ?? 0) + 1;
  }

  /// 作废 [trackId] 进行中的歌词请求（不影响别的曲目），返回新的单曲纪元。
  int _bumpTrackLyricsEpoch(String trackId) {
    final next = (_trackLyricsEpochs[trackId] ?? 0) + 1;
    _trackLyricsEpochs[trackId] = next;
    _lyricsInFlight.remove(trackId);
    return next;
  }

  /// 发出请求时记下的全局与单曲纪元都没变，结果才可以写缓存、通知视图。
  bool _isLyricsRequestCurrent(String trackId, int epoch, int trackEpoch) =>
      !_disposed &&
      epoch == _lyricsEpoch &&
      trackEpoch == (_trackLyricsEpochs[trackId] ?? 0);

  /// 清空歌词缓存（含智能持久化缓存与 AMLL / LRCLIB / QQ / 网易云本地缓存）：
  /// 已打开的歌词视图随之重新请求。各曲目选定的歌词来源一并清除（记录里是曲目 ID，
  /// 属于用户清理歌词痕迹时期望一起删掉的内容）。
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
      if (clearDisk != null || clearedPaths.contains(amllCache.directory.path)) {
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

  /// 作废内存里已解析的歌词（含进行中的请求），LRCLIB / QQ / 网易云的本地缓存保留：
  /// 开启「双语歌词」或变更富歌词策略时调用——已打开的歌词视图随之重新解析。
  void invalidateResolvedLyrics() {
    _lyricsEpoch++;
    _lyricsCache.clear();
    _ephemeralLyrics.clear();
    _lyricsInFlight.clear();
    _lyricsProbes.clear();
    _lyricsGeneration++;
    if (!_disposed) notifyListeners();
  }

  /// 重新获取一首歌的歌词：丢掉内存、智能持久化缓存与来源本地缓存后重新查（选错语言 / 版本时用）。
  Future<SpotifyLyrics> refetchLyrics(LyricsQuery query) async {
    // 只作废这首歌进行中的请求，别的曲目照常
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
    // 先删再写：命中的歌排到最新；只留最近 40 首，连续播放很久也不会无限增长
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

  /// 获取歌词（按 内存缓存 → 智能持久化磁盘缓存 → [LyricsResolver] 顺序）：
  /// 命中缓存直接返回零网络请求，并发请求合并为同一个 Future。
  ///
  /// 开启「优先富同步歌词」且先命中快速逐行歌词时，立即返回首帧逐行歌词并写入内存缓存，
  /// 后台继续向富同步源升级；升级命中后更新内存与磁盘缓存、递增 [lyricsGeneration] 并通知视图平滑切换。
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

  /// 解析配置签名加上这首歌选定的来源：换来源后旧的持久化结果不再命中。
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
        // 落盘只是加速下次打开：任何磁盘异常都不能让已解析好的歌词变成「暂无歌词」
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
          // 不落盘，但在内存里保留一段时间，免得视图重建时重新联网
          _storeEphemeralLyrics(trackId, resolved.lyrics);
        }
        if (!firstResult.isCompleted) {
          firstResult.complete(resolved.lyrics);
        }
        return;
      }

      // 已先发出快速逐行首帧：后台富同步 / 译文升级完成后通知视图、任务栏与车机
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
        // 后台某富源遇网络错误：不落盘，改存限时内存缓存（覆盖首帧），过期后下次打开再重试；
        // 本轮拿到的升级 / 译文照常交付给活跃视图、任务栏与车机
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
  // 官方发现流入口（Watch Feed）
  // ---------------------------------------------------------------------------

  /// 搜索页「Discover something new」；null 表示未加载或服务端没有该区块。
  WatchFeedShelf? _discoverShelf;
  bool _discoverLoading = false;
  bool _discoverLoaded = false;

  /// 以艺人热门曲目为种子的入口（「Explore 某艺人」），按艺人 id 缓存（无内容也缓存 null）。
  final Map<String, WatchFeedShelf?> _seedShelves = {};
  final Set<String> _seedLoading = {};

  WatchFeedShelf? get discoverShelf => _discoverShelf;
  bool get isDiscoverShelfLoading => _discoverLoading;

  WatchFeedShelf? seedShelfFor(String artistId) => _seedShelves[artistId];
  bool isSeedShelfLoading(String artistId) => _seedLoading.contains(artistId);

  /// 加载搜索页入口。幂等；失败按「没有该区块」处理（入口整体隐藏，不打扰用户）。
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

  /// 加载艺人页入口：取该艺人热门第一首作种子请求 discovery-from-seed。幂等，失败缓存为 null。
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

  /// 桌面版实体 feed 的第一页（艺人 / 专辑 / 歌单页操作行的入口按钮用来判断是否显示、取缩略图，
  /// 打开时直接复用）。按 feed URI 缓存；失败或没有内容缓存为 null（不显示入口）。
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

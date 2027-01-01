import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/constants/spotify_endpoints.dart';
import '../core/platform/flutify_platform.dart';
import '../l10n/app_locale.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/artist_overview.dart';
import '../models/catalog_page.dart';
import '../models/category.dart';
import '../models/device.dart';
import '../models/home_feed.dart';
import '../models/image.dart';
import '../models/lyrics.dart';
import '../models/playlist.dart';
import '../models/podcast.dart';
import '../models/share_target.dart';
import '../models/track.dart';
import '../models/track_credits.dart';
import '../models/user_profile.dart';
import 'apple_music/apple_music_artist_service.dart';
import 'auth/catalog_diagnostics.dart';
import 'auth/client_profile.dart';
import 'auth/playplay_desktop_auth_service.dart';
import 'auth/session_http_client.dart';
import 'auth/spotify_auth_service.dart';
import 'canvas/canvas_service.dart';
import 'connect/connect_service.dart';
import 'library/desktop_library_source.dart';
import 'library/library_source.dart';
import 'library/session_library_source.dart';
import 'library/web_api_library_source.dart';
import 'lyrics_service.dart';
import 'network/http2_client.dart';
import 'pathfinder/desktop_data_source.dart';
import 'pathfinder/pathfinder_client.dart';
import 'podcast/podcast_service.dart';
import 'rust_backend_bridge.dart';
import 'storage/auth_session_store.dart';
import 'watchfeed/watch_feed_decoder.dart';
import 'watchfeed/watch_feed_service.dart';

/// Failed to fetch data (not signed in, network error, bad API response).
/// [message] is a Simplified Chinese description that can be shown directly.
class SpotifyDataException implements Exception {
  final String message;
  final int? statusCode;

  /// The query was rejected as outdated: only a newer app can load it.
  final bool updateRequired;

  const SpotifyDataException(this.message, [this.statusCode])
    : updateRequired = false;

  SpotifyDataException.fromPathfinder(PathfinderException error)
    : message = error.hashStale ? error.message : '内容加载失败，请稍后重试',
      statusCode = error.statusCode >= 400 ? error.statusCode : null,
      updateRequired = error.hashStale;

  /// The content wasn't found (built locally, not from a Spotify response);
  /// callers check with `identical`, never by comparing the message.
  static const SpotifyDataException notFound = SpotifyDataException(
    '没有找到对应的内容',
  );

  /// Sign-in required.
  static const SpotifyDataException notSignedIn = SpotifyDataException(
    '请先登录 Spotify 账号',
  );

  @override
  String toString() =>
      statusCode == null ? message : '$message（HTTP $statusCode）';
}

/// Data layer: only talks to real Spotify APIs, with no sample / offline
/// fallback.
///
/// - Desktop OAuth sessions: internal APIs (Pathfinder GraphQL + spclient),
///   see [DesktopDataSource]; no longer requests the public Web API, which is
///   persistently rate-limited for that client_id;
/// - Other sessions / manual token: the public Web API (api.spotify.com).
///
/// Failure conventions:
/// - Not signed in (no access_token): list methods return empty lists, single
///   entity methods throw [SpotifyDataException.notSignedIn];
/// - List methods also throw [SpotifyDataException] when a request fails, and
///   the Provider decides how to show the error; "secondary lists" like track
///   / album lists return empty lists on failure so the main detail page isn't
///   blocked.
class SpotifyApiService {
  final AuthSessionStore _storage;
  final CatalogDiagnostics _client;
  CatalogDiagnostics get diagnostics => _client;
  late final CanvasService canvas = CanvasService(
    _client,
    headers: _headers,
    useRustSession: () => !_useDesktopOAuth,
  );

  /// Apple Music artist header images / motion video (public catalog API,
  /// unrelated to the Spotify account).
  /// No requests are made in tests ([FlutifyPlatform.isTest]).
  late final AppleMusicArtistService appleMusicArtist = AppleMusicArtistService(
    _client,
    enabled: !FlutifyPlatform.isTest,
  );

  /// The official vertical discovery feed (Watch Feed): "Discover something
  /// new" on the search page plus the feed itself.
  late final WatchFeedService watchFeed = WatchFeedService(
    _client,
    headers: _headers,
    useRustSession: () => !_hasCustomClient && !_useDesktopOAuth,
    decoder: _watchFeedDecoder ?? const RustWatchFeedDecoder(),
  );
  final WatchFeedDecoder? _watchFeedDecoder;

  /// Auth service; once attached, access_token is renewed automatically before
  /// each request. When not attached, only the manually entered token is used.
  SpotifyAuthService? _auth;
  final bool _hasCustomClient;

  PlayPlayDesktopAuthService? _desktopAuth;

  /// Whether requests go out as the desktop client: always in a Desktop
  /// session, and in a Web session once the optional Desktop grant is in use.
  bool get _useDesktopOAuth =>
      _useDesktop &&
      (_storage.isDesktopSession || _desktopAuth?.useForApi == true);

  // The Rust session always renews Web credentials. Keep its caches and
  // requests separate from the explicitly authenticated Desktop requests.
  DesktopDataSource get _desktop =>
      _useDesktopOAuth ? _oauthCatalog : _webCatalog;

  late final DesktopDataSource _oauthCatalog = DesktopDataSource(
    _client,
    headers: _desktopHeaders,
    onUnauthorized: _forceRefreshDesktopAuth,
    language: () => AppLocale.spotifyLanguage,
  );

  late final DesktopDataSource _webCatalog = DesktopDataSource(
    _client,
    headers: _webHeaders,
    onUnauthorized: _forceRefreshWebAuth,
    language: () => AppLocale.spotifyLanguage,
    useRustBackend: !_hasCustomClient,
  );

  /// Lyrics service (color-lyrics).
  late final LyricsService lyrics = LyricsService(
    _client,
    headers: _headers,
    onUnauthorized: () =>
        _useDesktopOAuth ? _forceRefreshDesktopAuth() : _forceRefreshWebAuth(),
    useRustSession: () => !_useDesktopOAuth,
  );

  /// Podcast show page data (server-rendered state of open.spotify.com; no
  /// auth, no rate limit).
  late final PodcastService _podcast = PodcastService(
    _client,
    !_hasCustomClient,
  );

  /// Spotify Connect remote service (dealer long-lived connection +
  /// connect-state); created lazily and only goes online after `start()`.
  /// Only available for desktop sessions; see [supportsConnect].
  late final ConnectService connect = ConnectService(
    client: _client,
    headers: _headers,
    deviceId: () => _storage.deviceId,
    useRustSession: () => !_storage.isDesktopSession,
  );

  LibrarySource _libraryFor(DesktopDataSource data, {required bool oauth}) =>
      DesktopLibrarySource(
        client: _client,
        headers: oauth ? _desktopHeaders : _webHeaders,
        onUnauthorized: oauth ? _forceRefreshDesktopAuth : _forceRefreshWebAuth,
        data: data,
        username: () => _storage.username,
        signedIn: () => isConfigured,
        useRustBackend: !oauth && !_hasCustomClient,
      );

  late final _oauthLibrary = _libraryFor(_oauthCatalog, oauth: true);
  late final _webLibrary = _libraryFor(_webCatalog, oauth: false);

  late final LibrarySource library = SessionLibrarySource(
    useDesktop: () => _useDesktop,
    beforeRead: _prepareRead,
    desktop: () => _useDesktopOAuth ? _oauthLibrary : _webLibrary,
    web: WebApiLibrarySource(
      client: _client,
      headers: _webHeaders,
      baseUrl: () => _baseUrl,
      username: () => _storage.username,
      signedIn: () => isConfigured,
    ),
  );

  /// [watchFeedDecoder] is only for test injection (unit tests don't load the
  /// Rust core).
  SpotifyApiService(
    this._storage, [
    http.Client? client,
    WatchFeedDecoder? watchFeedDecoder,
  ]) : _watchFeedDecoder = watchFeedDecoder,
       _hasCustomClient = client != null,
       _client = CatalogDiagnostics(
         SessionHttpClient(_storage, client ?? appHttpClient()),
       );

  /// Check the actual request headers on an uncached, read-only playlist
  /// request. Only an explicit tap in the diagnostics panel triggers this.
  Future<void> checkPlaylistAccess() async {
    final epoch = _storage.sessionEpoch;
    final user = _storage.username;
    if (!_useDesktop || user.isEmpty) throw SpotifyDataException.notSignedIn;
    final headers = await _headers();
    _storage.checkSession(epoch);
    if (_storage.username != user) throw SpotifyDataException.notSignedIn;
    final url = Uri.parse(
      '${SpotifyEndpoints.defaultSpClientBase}/playlist/v2/user/'
      '${Uri.encodeComponent(user)}/rootlist?from=0&length=1',
    );
    await _client
        .get(url, headers: headers)
        .timeout(const Duration(seconds: 20));
  }

  void attachAuth(SpotifyAuthService auth) {
    _auth = auth;
    RustBackendBridge.syncSession(_storage);
  }

  void attachDesktopAuth(PlayPlayDesktopAuthService auth) {
    _desktopAuth = auth;
  }

  /// Whether the desktop internal APIs are in use.
  bool get _useDesktop => isConfigured && _auth?.isLoggedIn == true;

  /// Whether Spotify Connect remote control is supported: dealer /
  /// connect-state only accept tokens and client identity from desktop
  /// sessions.
  bool get supportsConnect => _useDesktop;

  // Choose the identity before looking up a cached page or building a
  // request. The two catalogs and library implementations stay separate.
  Future<void> _prepareRead() async {
    final desktop = _desktopAuth;
    if (desktop == null || !_useDesktop || _storage.isDesktopSession) return;
    final epoch = _storage.sessionEpoch;
    final user = _storage.username;
    await desktop.prepareForRead();
    if (desktop.fellBackToWeb) {
      await _auth!.ensureAccessToken();
    }
    _storage.checkSession(epoch);
    if (user != _storage.username) throw SpotifyDataException.notSignedIn;
  }

  Future<Map<String, String>> _headers() async {
    await _prepareRead();
    return _useDesktopOAuth ? _desktopHeaders() : _webHeaders();
  }

  /// Headers of the current session, for services that talk to Spotify
  /// directly.
  Future<Map<String, String>> sessionHeaders() => _headers();

  Future<Map<String, String>> _desktopHeaders() async {
    final epoch = _storage.sessionEpoch;
    final String access;
    final String client;
    if (_storage.isDesktopSession) {
      final auth = _auth!;
      (access, client) = await (
        auth.ensureAccessToken(),
        auth.ensureClientToken(),
      ).wait;
      _storage.checkSession(epoch);
    } else {
      final auth = _desktopAuth!;
      if (!auth.useForApi) throw SpotifyDataException.notSignedIn;
      (access, client) = await (
        auth.ensureDesktopAccessToken(),
        auth.ensureDesktopClientToken(),
      ).wait;
      _storage.checkSession(epoch);
      if (!auth.useForApi) throw SpotifyDataException.notSignedIn;
    }
    const profile = SpotifyClientProfile.desktop;
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Accept-Language': AppLocale.spotifyLanguage,
      'Authorization': 'Bearer $access',
      'client-token': client,
      'user-agent': profile.userAgent,
      ...profile.headers,
    };
  }

  static const Duration _forceRefreshCooldown = Duration(seconds: 15);
  DateTime? _lastForcedDesktopRefresh;
  DateTime? _lastForcedWebRefresh;

  Future<void> _forceRefreshDesktopAuth() async {
    final now = DateTime.now();
    final last = _lastForcedDesktopRefresh;
    if (last != null && now.difference(last) < _forceRefreshCooldown) return;
    _lastForcedDesktopRefresh = now;
    if (_storage.isDesktopSession) {
      await _auth?.refreshAccessToken();
    } else if (_desktopAuth?.useForApi == true) {
      await _desktopAuth!.ensureDesktopAccessToken(forceRefresh: true);
    }
  }

  Future<void> _forceRefreshWebAuth() async {
    final now = DateTime.now();
    final last = _lastForcedWebRefresh;
    if (last != null && now.difference(last) < _forceRefreshCooldown) return;
    _lastForcedWebRefresh = now;
    final auth = _auth;
    if (auth != null && auth.isLoggedIn) {
      await auth.refreshAccessToken();
    }
  }

  /// Request headers: when signed in, ensures access_token is valid before
  /// sending. If renewal fails while the cached token is already expired,
  /// propagates the error instead of sending a guaranteed-401 stale token.
  Future<Map<String, String>> _webHeaders() async {
    final auth = _auth;
    if (auth != null && auth.isLoggedIn) {
      try {
        await auth.ensureAccessToken();
      } catch (_) {
        if (!auth.hasFreshAccessToken) rethrow;
      }
      if (_storage.clientToken.isEmpty) {
        try {
          await auth.ensureClientToken();
        } catch (_) {}
      }
    }
    final token = _storage.accessToken;
    final clientToken = _storage.clientToken;
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Accept-Language': AppLocale.spotifyLanguage,
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (clientToken.isNotEmpty) 'client-token': clientToken,
      // UA / app-platform / spotify-app-version matching the token's client
      // (empty for developer-app OAuth)
      ...?auth?.clientHeaders,
    };
  }

  String get _baseUrl => _storage.apiBaseUrl.trim().isEmpty
      ? SpotifyEndpoints.defaultWebApiBase
      : _storage.apiBaseUrl;

  /// Whether a usable access_token exists (signed in or entered manually).
  bool get isConfigured => _storage.accessToken.isNotEmpty;

  /// GETs the Web API and parses a JSON object; throws [SpotifyDataException]
  /// on non-200.
  Future<Map<String, dynamic>> _getJson(String path) async {
    final http.Response res;
    try {
      res = await _client.get(
        Uri.parse('$_baseUrl$path'),
        headers: await _webHeaders(),
      );
    } catch (e) {
      throw SpotifyDataException('网络请求失败，请检查网络：$e');
    }
    if (res.statusCode != 200) {
      throw SpotifyDataException('请求失败', res.statusCode);
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    if (json is! Map<String, dynamic>) {
      throw const SpotifyDataException('服务端返回了无法识别的数据');
    }
    return json;
  }

  /// Fetches via desktop internal APIs: a null result (entity doesn't exist) or
  /// an error both become [SpotifyDataException].
  Future<T> _desktopLoad<T>(Future<T?> Function() load) async {
    try {
      await _prepareRead();
      final value = await load();
      if (value == null) throw SpotifyDataException.notFound;
      return value;
    } on SpotifyDataException {
      rethrow;
    } on PathfinderException catch (e) {
      // The stale-hash message is user-facing (it guides them to update the
      // client), so pass it through without the "failed to load" prefix
      throw SpotifyDataException.fromPathfinder(e);
    } catch (e) {
      throw SpotifyDataException('加载失败：$e');
    }
  }

  /// Paginated lists must distinguish request/protocol failures from the end of
  /// a collection. Never expose transport response bodies or credentials here.
  Future<T> _catalogLoad<T>(Future<T> Function() load) async {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    try {
      await _prepareRead();
      return await load();
    } on SpotifyDataException catch (e) {
      throw SpotifyDataException('内容加载失败，请稍后重试', e.statusCode);
    } on PathfinderException catch (e) {
      throw SpotifyDataException(
        e.hashStale ? e.message : '内容加载失败，请稍后重试',
        e.statusCode,
      );
    } on FormatException {
      throw const SpotifyDataException('服务器分页数据异常，请重试');
    } catch (_) {
      throw const SpotifyDataException('内容加载失败，请稍后重试');
    }
  }

  static void _validateCatalogPage(int offset, int limit) {
    if (offset < 0 || limit < 1 || limit > 50) {
      throw ArgumentError('Catalog offset must be non-negative and limit 1–50');
    }
  }

  static CatalogPage<T> _webCatalogPage<T>(
    Object? value,
    T Function(Map<String, dynamic>) parse, {
    required int offset,
    required int limit,
    int? maxOffset,
  }) {
    if (value is! Map<String, dynamic> || value['items'] is! List) {
      throw const FormatException('Missing catalog items');
    }
    final rawItems = value['items'] as List;
    final total = value['total'];
    final next = value['next'];
    if (total != null && (total is! int || total < 0) ||
        next != null && next is! String ||
        value['offset'] != null && value['offset'] != offset) {
      throw const FormatException('Invalid catalog pagination');
    }
    // Only read the next offset; never fetch a response-provided URL.
    final nextOffset = next is String
        ? int.tryParse(Uri.tryParse(next)?.queryParameters['offset'] ?? '')
        : null;
    final page = CatalogPage<T>.fromSlice(
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .where(
            (item) => item['id'] is String && (item['id'] as String).isNotEmpty,
          )
          .map(parse)
          .toList(),
      offset: offset,
      limit: limit,
      rawCount: rawItems.length,
      total: total as int?,
      nextOffset: nextOffset,
      hasNextPage: value.containsKey('next') ? next != null : null,
    );
    return maxOffset != null &&
            page.nextOffset != null &&
            page.nextOffset! > maxOffset
        ? CatalogPage(items: page.items, offset: page.offset, total: page.total)
        : page;
  }

  // ---------------------------------------------------------------------------
  // Current user
  // ---------------------------------------------------------------------------
  Future<SpotifyUser> getCurrentUser() async {
    if (!isConfigured) return SpotifyUser.guest;
    final auth = _auth;
    if (_useDesktop && auth != null) {
      // Nickname and avatar were already fetched from the internal profile API
      // at sign-in
      return SpotifyUser(
        id: auth.username,
        displayName: auth.displayName.isEmpty
            ? 'Spotify User'
            : auth.displayName,
        images: auth.avatarUrl.isEmpty
            ? const []
            : [SpotifyImage(url: auth.avatarUrl)],
      );
    }
    return SpotifyUser.fromJson(await _getJson(SpotifyEndpoints.me));
  }

  // ---------------------------------------------------------------------------
  // Home / browse
  // ---------------------------------------------------------------------------
  /// Home. [facet] is the filter chip id (empty = all).
  ///
  /// Desktop sessions: the same home query as the official desktop client,
  /// fully restoring the sections;
  /// other sessions: the public Web API has no home endpoint, so a single shelf
  /// is built from recommended playlists ([facet] has no effect).
  Future<HomeFeed> getHome({String facet = ''}) async {
    if (!isConfigured) return HomeFeed.empty;
    if (_useDesktop) return _desktopLoad(() => _desktop.home(facet: facet));

    final data = await _getJson(
      '${SpotifyEndpoints.featuredPlaylists}?limit=20',
    );
    final items = (data['playlists'] as Map<String, dynamic>?)?['items'];
    final playlists = items is List
        ? items
              .whereType<Map<String, dynamic>>()
              .map(SpotifyPlaylist.fromJson)
              .toList()
        : const [];
    if (playlists.isEmpty) return HomeFeed.empty;
    return HomeFeed(
      sections: [
        HomeSection(
          uri: 'spotify:section:featured',
          kind: HomeSectionKind.shelf,
          title: (data['message'] as String?) ?? '',
          items: [
            for (final p in playlists)
              HomeItem(
                kind: HomeItemKind.playlist,
                uri: p.contextUri,
                title: p.name,
                subtitle: p.description,
                images: p.images,
                playlist: p,
              ),
          ],
        ),
      ],
    );
  }

  /// "Show all": more items for one section. Throws [SpotifyDataException] when
  /// the section can't be found (home was refreshed with a new set).
  Future<HomeSection> getHomeSection(String uri, {String facet = ''}) async {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    if (_useDesktop) {
      return _desktopLoad(() => _desktop.homeSection(uri, facet: facet));
    }
    final home = await getHome();
    return home.sections.firstWhere(
      (s) => s.uri == uri,
      orElse: () => throw SpotifyDataException.notFound,
    );
  }

  Future<List<SpotifyCategory>> getCategories() async {
    if (!isConfigured) return const [];
    if (_useDesktop) return _desktopLoad(() => _desktop.categories());

    final data = await _getJson('${SpotifyEndpoints.categories}?limit=20');
    final items = (data['categories'] as Map<String, dynamic>?)?['items'];
    return items is List
        ? items
              .whereType<Map<String, dynamic>>()
              .map(SpotifyCategory.fromJson)
              .toList()
        : const [];
  }

  /// Category page: sections and their items.
  ///
  /// Desktop sessions use Pathfinder `browsePage` ([idOrUri] is a category URI
  /// returned by browseAll); for other sessions the public Web API has no
  /// sections, so the category's playlists are put into one fallback section.
  Future<List<HomeSection>> getBrowsePage(String idOrUri) async {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    if (_useDesktop) return _desktopLoad(() => _desktop.browsePage(idOrUri));

    final id = idOrUri.split(':').last;
    final data = await _getJson(
      '${SpotifyEndpoints.categoryPlaylists.replaceAll('{category_id}', id)}?limit=20',
    );
    final items = (data['playlists'] as Map<String, dynamic>?)?['items'];
    final playlists = items is List
        ? items
              .whereType<Map<String, dynamic>>()
              .map(SpotifyPlaylist.fromJson)
              .toList()
        : const <SpotifyPlaylist>[];
    if (playlists.isEmpty) return const [];
    return [
      HomeSection(
        uri: 'spotify:section:category_$id',
        kind: HomeSectionKind.shelf,
        title: '',
        items: [
          for (final p in playlists)
            HomeItem(
              kind: HomeItemKind.playlist,
              uri: p.contextUri,
              title: p.name,
              subtitle: p.description,
              images: p.images,
              playlist: p,
            ),
        ],
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Playlist / album / artist details
  // ---------------------------------------------------------------------------
  Future<SpotifyPlaylist> getPlaylist(String id) async {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    if (_useDesktop) return _desktopLoad(() => _desktop.playlist(id));
    return SpotifyPlaylist.fromJson(await _getJson('/playlists/$id'));
  }

  /// Lazily streams a playlist: returns the first 100 tracks so the page can
  /// render right away; later pages fill in incrementally in the background.
  Stream<SpotifyPlaylist> watchPlaylist(String id) async* {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    if (_useDesktop) {
      var emitted = false;
      try {
        await _prepareRead();
        await for (final snap in _desktop.watchPlaylist(id)) {
          emitted = true;
          yield snap;
        }
      } on SpotifyDataException {
        rethrow;
      } on PathfinderException catch (e) {
        throw SpotifyDataException.fromPathfinder(e);
      } catch (e) {
        throw SpotifyDataException('加载失败：$e');
      }
      if (!emitted) {
        throw const SpotifyDataException('未找到歌单', 404);
      }
      return;
    }
    yield SpotifyPlaylist.fromJson(await _getJson('/playlists/$id'));
  }

  Future<SpotifyAlbum> getAlbum(String id) async {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    if (_useDesktop) {
      return _desktopLoad(() async => (await _desktop.albumPage(id))?.album);
    }
    return SpotifyAlbum.fromJson(await _getJson('/albums/$id'));
  }

  Future<SpotifyArtist> getArtist(String id) async {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    if (_useDesktop) {
      return _desktopLoad(() async => (await _desktop.artistPage(id))?.artist);
    }
    return SpotifyArtist.fromJson(await _getJson('/artists/$id'));
  }

  /// Extra artist page sections (header image, bio, monthly listeners, latest
  /// release, albums / singles, similar artists).
  /// Only the internal APIs of desktop sessions provide these fields; other
  /// sessions or failures return empty info without blocking the artist page.
  Future<ArtistOverview> getArtistOverview(String id) async {
    if (!_useDesktop) return const ArtistOverview();
    try {
      await _prepareRead();
      return await _desktop.artistOverview(id);
    } catch (_) {
      return const ArtistOverview();
    }
  }

  /// Album tracks. /albums/{id}/tracks returns simplified tracks (no album
  /// field), so the album info is filled in here to make the cover and other
  /// fields available. Returns an empty list on failure.
  Future<List<SpotifyTrack>> getAlbumTracks(SpotifyAlbum album) async {
    if (!isConfigured) return const [];
    try {
      if (_useDesktop) {
        await _prepareRead();
        return (await _desktop.albumPage(album.id))?.tracks ?? const [];
      }
      final data = await _getJson('/albums/${album.id}/tracks?limit=50');
      final items = data['items'];
      return items is List
          ? items
                .whereType<Map<String, dynamic>>()
                .map((t) => SpotifyTrack.fromJson(t).copyWith(album: album))
                .toList()
          : const [];
    } catch (_) {
      return const [];
    }
  }

  /// One album-track page, including tracks beyond the legacy 50-track preview.
  /// Album metadata is restored because the Web API returns simplified tracks.
  Future<CatalogPage<SpotifyTrack>> getAlbumTracksPage(
    SpotifyAlbum album, {
    int offset = 0,
    int limit = 50,
  }) {
    _validateCatalogPage(offset, limit);
    return _catalogLoad(() async {
      if (_useDesktop) {
        return _desktop.albumTracksPage(album.id, offset: offset, limit: limit);
      }
      return _webCatalogPage(
        await _getJson(
          '/albums/${Uri.encodeComponent(album.id)}/tracks?offset=$offset&limit=$limit',
        ),
        (json) => SpotifyTrack.fromJson(json).copyWith(album: album),
        offset: offset,
        limit: limit,
      );
    });
  }

  /// Artist top tracks; returns an empty list on failure.
  Future<List<SpotifyTrack>> getArtistTopTracks(String id) async {
    if (!isConfigured) return const [];
    try {
      if (_useDesktop) {
        await _prepareRead();
        return (await _desktop.artistPage(id))?.topTracks ?? const [];
      }
      final data = await _getJson('/artists/$id/top-tracks?market=from_token');
      final items = data['tracks'];
      return items is List
          ? items
                .whereType<Map<String, dynamic>>()
                .map(SpotifyTrack.fromJson)
                .toList()
          : const [];
    } catch (_) {
      return const [];
    }
  }

  /// Track credits. Only available for desktop sessions (the public Web API has
  /// no equivalent endpoint).
  Future<TrackCredits> getTrackCredits(String trackId) async {
    if (!isConfigured || !_useDesktop) throw SpotifyDataException.notSignedIn;
    return _desktopLoad(() => _desktop.trackCredits(trackId));
  }

  /// The "song radio" playlist seeded by a track (only id and a placeholder
  /// name; the detail page loads the full playlist by id).
  /// Throws [SpotifyDataException] when the track has no radio.
  Future<SpotifyPlaylist> getSongRadio(SpotifyTrack track) async {
    if (!isConfigured || !_useDesktop) throw SpotifyDataException.notSignedIn;
    final id = await _desktopLoad(() => _desktop.songRadioPlaylistId(track.id));
    return SpotifyPlaylist(id: id, name: track.name);
  }

  /// The "artist radio" playlist seeded by an artist (only id and a placeholder
  /// name). Throws [SpotifyDataException] when the artist has no radio.
  Future<SpotifyPlaylist> getArtistRadio(SpotifyArtist artist) async {
    if (!isConfigured || !_useDesktop) throw SpotifyDataException.notSignedIn;
    final id = await _desktopLoad(
      () => _desktop.artistRadioPlaylistId(artist.id),
    );
    return SpotifyPlaylist(id: id, name: artist.name);
  }

  /// Fetches full track info in batches by URI (used by playlist backup to
  /// complete tracks already saved in an external account).
  Future<List<SpotifyTrack>> getTracksByUris(List<String> uris) async {
    if (!isConfigured || !_useDesktop || uris.isEmpty) return const [];
    try {
      await _prepareRead();
      return await _desktop.tracksByUris(uris);
    } catch (_) {
      return const [];
    }
  }

  /// Fetches full info for a single track by ID.
  Future<SpotifyTrack> getTrack(String id) async {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    if (_useDesktop) {
      return _desktopLoad(() async {
        final tracks = await _desktop.tracksByUris(['spotify:track:$id']);
        return tracks.isEmpty ? null : tracks.first;
      });
    }
    return SpotifyTrack.fromJson(await _getJson('/tracks/$id'));
  }

  /// Fetches full info for a single track by URI or share link (used to fill in
  /// artist / cover for Connect remote tracks and for direct jumps from the
  /// search box).
  Future<SpotifyTrack?> getTrackByUri(String uri) async {
    if (!isConfigured) return null;
    final link = SpotifyLink.parse(uri);
    final trackId = link?.kind == ShareKind.track
        ? link!.id
        : (uri.startsWith('spotify:track:') ? uri.substring(14) : '');
    if (trackId.isEmpty) return null;
    try {
      return await getTrack(trackId);
    } catch (_) {
      return null;
    }
  }

  /// Display name of a playback context (playlist / album / artist / podcast),
  /// used to fill in the name in the player screen's top bar; returns an empty
  /// string when unavailable.
  ///
  /// Playlists fetch only the summary (no tracks), so a Connect remote context
  /// switch doesn't download a whole playlist for one title.
  Future<String> getContextName(String uri) async {
    if (!isConfigured) return '';
    final parts = uri.split(':');
    if (parts.length < 3 || parts.first != 'spotify') return '';
    final kind = parts[parts.length - 2];
    final id = parts.last;
    try {
      return switch (kind) {
        'playlist' when _useDesktop => await _desktopLoad(
          () async => (await _desktop.playlistSummary(id))?.name ?? '',
        ),
        'playlist' => (await getPlaylist(id)).name,
        'album' => (await getAlbum(id)).name,
        'artist' => (await getArtist(id)).name,
        'show' => (await getPodcastShow(id)).name,
        _ => '',
      };
    } catch (_) {
      return '';
    }
  }

  /// Artist discography; returns an empty list on failure.
  Future<List<SpotifyAlbum>> getArtistAlbums(String id) async {
    if (!isConfigured) return const [];
    try {
      return (await getArtistAlbumsPage(id)).items;
    } catch (_) {
      return const [];
    }
  }

  /// Full available discography is exposed incrementally, never as an eagerly
  /// fetched list. The Web API also includes compilations and appearances.
  Future<CatalogPage<SpotifyAlbum>> getArtistAlbumsPage(
    String id, {
    int offset = 0,
    int limit = 20,
  }) {
    _validateCatalogPage(offset, limit);
    return _catalogLoad(() async {
      if (_useDesktop) {
        return _desktop.artistAlbumsPage(id, offset: offset, limit: limit);
      }
      // Current Web API artist-album requests allow at most ten items.
      final webLimit = limit.clamp(1, 10);
      return _webCatalogPage(
        await _getJson(
          '/artists/${Uri.encodeComponent(id)}/albums'
          '?include_groups=album,single,compilation,appears_on&offset=$offset&limit=$webLimit',
        ),
        SpotifyAlbum.fromJson,
        offset: offset,
        limit: webLimit,
      );
    });
  }

  /// One bounded slice of artist-credited songs from the available discography.
  /// A call visits at most one album-track page and, if needed, one release page.
  /// Popular tracks remain a separate preview; this is not a popularity ranking.
  Future<ArtistTracksPage> getArtistTracksPage(
    String artistId, {
    ArtistTracksCursor? cursor,
    int limit = 50,
  }) async {
    _validateCatalogPage(cursor?.trackOffset ?? 0, limit);
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    if (cursor != null && cursor.artistId != artistId) {
      throw ArgumentError('The song cursor belongs to a different artist');
    }
    final albums = [...?cursor?.pendingAlbums];
    var albumOffset = cursor == null ? 0 : cursor.nextAlbumOffset;
    var trackOffset = cursor?.trackOffset ?? 0;
    if (albums.isEmpty && albumOffset != null) {
      final releases = await getArtistAlbumsPage(
        artistId,
        offset: albumOffset,
        limit: 10,
      );
      albums.addAll(releases.items);
      albumOffset = releases.nextOffset;
      trackOffset = 0;
    }

    ArtistTracksCursor? continuation() => albums.isEmpty && albumOffset == null
        ? null
        : ArtistTracksCursor(
            artistId: artistId,
            pendingAlbums: List.unmodifiable(albums),
            nextAlbumOffset: albumOffset,
            trackOffset: trackOffset,
          );

    if (albums.isEmpty) {
      return ArtistTracksPage(items: const [], nextCursor: continuation());
    }
    final album = albums.first;
    final tracks = await getAlbumTracksPage(
      album,
      offset: trackOffset,
      limit: limit,
    );
    // Compilations may include unrelated artists. Missing per-track credits are
    // retained for own releases rather than silently losing unavailable metadata.
    final ownRelease =
        album.albumType.toLowerCase() != 'compilation' &&
        album.artists.any((artist) => artist.id == artistId);
    final items = tracks.items
        .where(
          (track) =>
              (track.artists.isEmpty && ownRelease) ||
              track.artists.any((artist) => artist.id == artistId),
        )
        .toList();
    if (tracks.hasMore) {
      trackOffset = tracks.nextOffset!;
    } else {
      albums.removeAt(0);
      trackOffset = 0;
    }
    return ArtistTracksPage(
      items: List.unmodifiable(items),
      nextCursor: continuation(),
    );
  }

  // ---------------------------------------------------------------------------
  // Podcasts
  // ---------------------------------------------------------------------------

  /// Show details and the latest episodes (available to all sessions; doesn't
  /// depend on authenticated APIs).
  Future<PodcastShow> getPodcastShow(String id) => _podcast.fetchShow(id);

  /// Episode details (including the parent show URI); for entry points that
  /// only carry an episode URI (recently played, etc.).
  Future<PodcastEpisode> getPodcastEpisode(String id) =>
      _podcast.fetchEpisode(id);

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------
  Future<Map<String, List<dynamic>>> search(String query) async {
    final clean = query.trim();
    final empty = <String, List<dynamic>>{
      'tracks': <SpotifyTrack>[],
      'artists': <SpotifyArtist>[],
      'playlists': <SpotifyPlaylist>[],
    };
    if (clean.isEmpty || !isConfigured) return empty;

    final page = await searchPage(clean, limit: 10);
    return {
      'tracks': page.tracks.items,
      'artists': page.artists.items,
      'playlists': page.playlists.items,
    };
  }

  /// Search one offset for all sections, or one section's own continuation.
  /// [type] is null/'all', 'tracks', 'artists', 'playlists' or 'podcasts'.
  /// Each section owns its raw next offset so filtered and duplicate items
  /// cannot skip results.
  Future<SearchPage> searchPage(
    String query, {
    int offset = 0,
    int limit = 20,
    String? type,
  }) async {
    _validateCatalogPage(offset, limit);
    if (!const [
      null,
      'all',
      'tracks',
      'artists',
      'playlists',
      'podcasts',
    ].contains(type)) {
      throw ArgumentError.value(type, 'type', 'Unsupported search section');
    }
    final clean = query.trim();
    if (clean.isEmpty) return const SearchPage();
    if (!_useDesktop && offset > 1000) {
      throw ArgumentError.value(
        offset,
        'offset',
        'Web search supports offsets up to 1000',
      );
    }
    return _catalogLoad(() async {
      final link = offset == 0 ? SpotifyLink.parse(clean) : null;
      if (link != null) {
        return _resolveSpotifyLinkPage(link, type: type);
      }
      if (_useDesktop) {
        return _desktop.searchPage(clean, offset: offset, limit: limit);
      }
      // Search currently caps each type at ten items; pagination is required.
      final webLimit = limit.clamp(1, 10);
      final apiType = switch (type) {
        'tracks' => 'track',
        'artists' => 'artist',
        'playlists' => 'playlist',
        'podcasts' => 'show',
        _ => 'track,artist,playlist,show',
      };
      final data = await _getJson(
        '/search?q=${Uri.encodeComponent(clean)}&type=$apiType&offset=$offset&limit=$webLimit',
      );
      final allTypes = type == null || type == 'all';
      if (allTypes &&
          !const [
            'tracks',
            'artists',
            'playlists',
            'shows',
          ].any(data.containsKey)) {
        throw const FormatException('Missing search results');
      }
      CatalogPage<T> section<T>(
        String key,
        T Function(Map<String, dynamic>) parse, {
        String? sectionType,
      }) {
        final targetType = sectionType ?? key;
        if ((!allTypes && type != targetType) ||
            (allTypes && !data.containsKey(key))) {
          return CatalogPage<T>(items: const [], offset: offset);
        }
        return _webCatalogPage(
          data[key],
          parse,
          offset: offset,
          limit: webLimit,
          maxOffset: 1000,
        );
      }

      return SearchPage(
        tracks: section('tracks', SpotifyTrack.fromJson),
        artists: section('artists', SpotifyArtist.fromJson),
        playlists: section('playlists', SpotifyPlaylist.fromJson),
        podcasts: section(
          'shows',
          PodcastShow.fromWebJson,
          sectionType: 'podcasts',
        ),
      );
    });
  }

  Future<SearchPage> _resolveSpotifyLinkPage(
    SpotifyLink link, {
    String? type,
  }) async {
    final allTypes = type == null || type == 'all';
    switch (link.kind) {
      case ShareKind.track:
        if (!allTypes && type != 'tracks') return const SearchPage();
        final track = await getTrack(link.id);
        return SearchPage(
          tracks: CatalogPage(items: [track], offset: 0, total: 1),
        );
      case ShareKind.artist:
        final artist = (allTypes || type == 'artists')
            ? await getArtist(link.id)
            : null;
        final topTracks = (allTypes || type == 'tracks')
            ? await getArtistTopTracks(link.id)
            : const <SpotifyTrack>[];
        return SearchPage(
          artists: artist == null
              ? const CatalogPage(items: [], offset: 0)
              : CatalogPage(items: [artist], offset: 0, total: 1),
          tracks: CatalogPage(
            items: topTracks,
            offset: 0,
            total: topTracks.length,
          ),
        );
      case ShareKind.playlist:
        if (!allTypes && type != 'playlists') return const SearchPage();
        final playlist = await getPlaylist(link.id);
        return SearchPage(
          playlists: CatalogPage(items: [playlist], offset: 0, total: 1),
        );
      case ShareKind.album:
        if (!allTypes && type != 'tracks') return const SearchPage();
        final album = await getAlbum(link.id);
        final tracks = await getAlbumTracks(album);
        return SearchPage(
          tracks: CatalogPage(items: tracks, offset: 0, total: tracks.length),
        );
    }
  }

  // ---------------------------------------------------------------------------
  // Spotify Connect devices
  // ---------------------------------------------------------------------------
  Future<List<SpotifyDevice>> getDevices() async {
    if (!isConfigured) return const [];
    // The device list needs a dealer connection registration (connect-state),
    // which desktop sessions don't provide yet; avoids requests to the
    // rate-limited Web API
    if (_useDesktop) return const [];

    try {
      final data = await _getJson(SpotifyEndpoints.playerDevices);
      final items = data['devices'];
      return items is List
          ? items
                .whereType<Map<String, dynamic>>()
                .map(SpotifyDevice.fromJson)
                .toList()
          : const [];
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------------------
  // Lyrics (spclient color-lyrics)
  // ---------------------------------------------------------------------------

  /// Fetches lyrics: no lyrics returns empty lyrics (cacheable); network / auth
  /// errors throw [LyricsException] (should not be cached).
  Future<SpotifyLyrics> getLyrics(String trackId) {
    if (!isConfigured) return Future.value(const SpotifyLyrics(lines: []));
    return lyrics.fetch(trackId);
  }

  // ---------------------------------------------------------------------------
  // Audio analysis (spclient audio-attributes)
  // ---------------------------------------------------------------------------

  /// Raw audio analysis of [trackId] (beats, bars, loudness segments), the
  /// lyrics background's beat source where the audio itself can't be read;
  /// null when Spotify has none for the track (404). Other failures throw
  /// [SpotifyDataException].
  Future<Uint8List?> getAudioAnalysis(String trackId) async {
    if (!isConfigured) throw SpotifyDataException.notSignedIn;
    final path = SpotifyEndpoints.spclientAudioAnalysis.replaceAll(
      '{track_id}',
      trackId,
    );
    final headers = await _headers();
    final http.Response res;
    try {
      res = await _client.get(
        Uri.parse('${SpotifyEndpoints.defaultSpClientBase}$path?format=json'),
        headers: {
          // Without an official client identity, declare as the web player
          if (!headers.containsKey('app-platform')) 'app-platform': 'WebPlayer',
          ...headers,
          'Accept': 'application/json',
        },
      );
    } catch (e) {
      throw SpotifyDataException('网络请求失败：$e');
    }
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) {
      throw SpotifyDataException('节拍分析获取失败', res.statusCode);
    }
    return res.bodyBytes;
  }
}

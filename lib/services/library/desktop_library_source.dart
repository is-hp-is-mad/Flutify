import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../core/constants/spotify_endpoints.dart';
import '../../core/rust_core.dart';
import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/editable_playlist.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/auth_constants.dart';
import '../pathfinder/desktop_data_source.dart';
import '../rust_backend_bridge.dart';
import 'collection_codec.dart';
import 'http_error_detail.dart';
import 'library_source.dart';
import 'rootlist_parser.dart';

/// Library for desktop sessions: the same internal APIs as the official
/// desktop client.
///
/// - Liked songs / saved albums / followed artists: spclient
///   `collection/v2/paging` (protobuf pages with only URIs and times), with
///   details filled in by Pathfinder `decorateContextTracks` (tracks) /
///   `getAlbum` (albums) / `queryArtistOverview` (artists); the detail
///   requests have limited concurrency and only cover the newest N entries
///   (see the `*Limit` fields), so a large library doesn't fire hundreds of
///   requests at once;
/// - Playlists: spclient `playlist/v2/user/{username}/rootlist` (JSON);
///   entries missing a name / cover get one more playlist summary lookup;
/// - Writes (like / save / follow): `collection/v2/write`;
/// - Adding / removing playlists in the library:
///   `playlist/v2/user/{username}/rootlist/changes` (ADD / REM); a new
///   playlist is created with `POST playlist/v2/playlist`, added to the top
///   of the rootlist, and its tracks written with Pathfinder `addToPlaylist`,
///   the same as open.spotify.com (whose `addToLibrary` mutation doesn't
///   accept playlist URIs).
class DesktopLibrarySource implements LibrarySource {
  static const String _spclient = SpotifyEndpoints.defaultSpClientBase;

  /// Page size and maximum page count (capped at 300 × 50 = 15000 entries).
  static const int _pageSize = 300;
  static const int _maxPages = 50;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;
  final DesktopDataSource _data;
  final String Function() _username;
  final bool Function() _signedIn;

  /// Maximum number of entries to fill in details for (the newest N; null
  /// reads every paged entry).
  final int? trackLimit;
  final int albumLimit;
  final int artistLimit;
  final int playlistLimit;
  final bool useRustBackend;

  DesktopLibrarySource({
    required this._client,
    required this._headers,
    Future<void> Function()? onUnauthorized,
    required this._data,
    required this._username,
    required this._signedIn,
    this.trackLimit,
    this.albumLimit = 100,
    this.artistLimit = 60,
    this.playlistLimit = 300,
    this.useRustBackend = false,
  }) : onUnauthorizedCallback = onUnauthorized;

  final Future<void> Function()? onUnauthorizedCallback;

  Future<http.Response> _sendWith401Retry(
    Future<http.Response> Function() send,
  ) async {
    var res = await send();
    final refresh = onUnauthorizedCallback;
    if (res.statusCode == 401 && refresh != null) {
      try {
        await refresh();
        res = await send();
      } catch (_) {}
    }
    return res;
  }

  @override
  bool get isSignedIn => _signedIn();

  bool get _hasUsername => _signedIn() && _username().isNotEmpty;

  @override
  String get accountId => _username();

  // ---------------------------------------------------------------------------
  // Reading
  // ---------------------------------------------------------------------------

  @override
  Future<List<SpotifyTrack>> fetchLikedTracks() async {
    if (!isSignedIn) return const [];
    final limit = trackLimit;
    if (_hasUsername) {
      try {
        final entries = await _collection(
          CollectionCodec.setCollection,
          'track',
        );
        if (entries.isNotEmpty) {
          final kept = limit == null ? entries : entries.take(limit).toList();
          // Must be complete: a list missing batches would overwrite the
          // cache, and playback would wrap back to the start of the playlist at
          // the end of that stretch. Throws on failure; the library keeps the
          // previous cache and records the error.
          final tracks = await _data.tracksByUris([
            for (final e in kept) e.uri,
          ], complete: true);
          // added_at of saved entries is in seconds; the filled-in tracks are
          // matched back by id
          final addedAt = {
            for (final e in kept)
              if (e.addedAt > 0)
                e.id: DateTime.fromMillisecondsSinceEpoch(e.addedAt * 1000),
          };
          return [for (final t in tracks) t.copyWith(addedAt: addedAt[t.id])];
        }
      } catch (e) {
        // Fall back to Pathfinder fetchLibraryTracks when collection/v2 is
        // unavailable or returns nothing (same as open.spotify.com)
        try {
          return await _data.likedTracks(limit: limit);
        } catch (_) {
          rethrow;
        }
      }
    }
    return _data.likedTracks(limit: limit);
  }

  @override
  Future<List<SpotifyAlbum>> fetchAlbums() async {
    if (!_hasUsername) return const [];
    final entries = (await _collection(
      CollectionCodec.setCollection,
      'album',
    )).take(albumLimit).toList();
    final albums = await _pooled(
      entries,
      4,
      (e) async => (await _data.albumPage(e.id))?.album,
    );
    return albums.whereType<SpotifyAlbum>().toList();
  }

  @override
  Future<List<SpotifyArtist>> fetchArtists() async {
    if (!_hasUsername) return const [];
    final entries = (await _collection(
      CollectionCodec.setArtist,
      'artist',
    )).take(artistLimit).toList();
    final artists = await _pooled(
      entries,
      3,
      (e) async => (await _data.artistPage(e.id))?.artist,
    );
    return artists.whereType<SpotifyArtist>().toList();
  }

  Future<List<SpotifyPlaylist>> _rootlistPages(String user) async {
    final playlists = <SpotifyPlaylist>[];
    var offset = 0;
    int? total;
    for (var page = 0; page < _maxPages; page++) {
      final res = await _sendWith401Retry(
        () async => _client.get(
          Uri.parse(
            '$_spclient/playlist/v2/user/${Uri.encodeComponent(user)}/rootlist'
            '?decorate=revision,attributes,length,owner&from=$offset&length=$playlistLimit',
          ),
          headers: await _headers(),
        ),
      );
      if (res.statusCode != 200) {
        throw LibrarySourceException(
          '读取歌单失败',
          res.statusCode,
          LibraryErrorKind.readFailed,
        );
      }

      final Map<String, dynamic> json;
      try {
        json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      } catch (e) {
        throw LibrarySourceException(
          '歌单数据格式异常：$e',
          null,
          LibraryErrorKind.badResponse,
          '$e',
        );
      }
      playlists.addAll(RootlistParser.parse(json));
      // Offsets count raw items, including folder markers, not just playlists.
      final contents = json['contents'];
      final items = contents is Map ? contents['items'] : null;
      if (items is! List || items.isEmpty) break;
      offset += items.length;
      total ??= int.tryParse('${json['length']}');
      if (total != null ? offset >= total : contents['truncated'] != true) {
        break;
      }
    }
    return playlists;
  }

  @override
  Future<List<SpotifyPlaylist>> fetchPlaylists() async {
    if (!_hasUsername) return const [];
    final user = _username();
    List<SpotifyPlaylist>? playlists;
    if (useRustBackend && RustCore.ready) {
      final url =
          '$_spclient/playlist/v2/user/${Uri.encodeComponent(user)}/rootlist'
          '?decorate=revision,attributes,length,owner&from=0&length=$playlistLimit';
      final proxy = await RustBackendBridge.proxyForUrl(url);
      if (proxy != null) {
        final dtos = await rust.rustFetchRootlist(
          spclientBase: _spclient,
          username: Uri.encodeComponent(user),
          proxy: proxy,
        );
        playlists = [
          for (final d in dtos) RustBackendBridge.playlistSummaryFromDto(d),
        ];
      }
    }
    playlists ??= await _rootlistPages(user);

    // Entries from the rootlist without metadata (empty name) get a summary
    // lookup; those still without a cover (self-made playlists with no cover
    // set) get a 2×2 grid of the first few tracks' album covers. If any step
    // fails the original entry is kept, and the UI shows `未命名` / a
    // placeholder icon
    return _pooled(playlists, 4, (p) async {
      var result = p;
      try {
        if (result.name.isEmpty) {
          result = await _data.playlistSummary(p.id) ?? result;
        }
        if (result.images.isEmpty) {
          final cover = await _data.playlistMosaic(p.id);
          if (cover.isNotEmpty) result = result.copyWith(images: cover);
        }
      } catch (_) {
        // Cover / name are only decoration; failures don't affect the playlist
        // list
      }
      return result;
    });
  }

  /// Reads set [set] page by page, keeping only entries of type [kind],
  /// sorted by time added from newest to oldest.
  Future<List<CollectionEntry>> _collection(String set, String kind) async {
    final user = _username();
    if (useRustBackend && RustCore.ready) {
      try {
        final proxy = await RustBackendBridge.proxyForUrl(
          '$_spclient/collection/v2/paging',
        );
        if (proxy != null) {
          final dtos = await rust.rustFetchCollectionEntries(
            spclientBase: _spclient,
            username: user,
            setName: set,
            kind: kind,
            maxPages: _maxPages,
            pageSize: _pageSize,
            proxy: proxy,
          );
          return [
            for (final dto in dtos)
              RustBackendBridge.collectionEntryFromDto(dto),
          ];
        }
      } catch (_) {
        // Fall back to the Dart implementation (e.g. environments that need
        // the Dart gateway/session hooks)
      }
    }
    final all = <CollectionEntry>[];
    var token = '';
    for (var page = 0; page < _maxPages; page++) {
      final body = CollectionCodec.encodePageRequest(
        username: user,
        set: set,
        token: token,
        limit: _pageSize,
      );
      final res = await _sendWith401Retry(
        () async => _client.post(
          Uri.parse('$_spclient/collection/v2/paging'),
          headers: {
            ...await _headers(),
            'Content-Type': CollectionCodec.contentType,
            'Accept': CollectionCodec.contentType,
          },
          body: body,
        ),
      );
      if (res.statusCode != 200) {
        throw LibrarySourceException(
          '读取收藏失败',
          res.statusCode,
          LibraryErrorKind.readFailed,
        );
      }
      final parsed = CollectionCodec.decodePage(res.bodyBytes);
      all.addAll(parsed.items.where((e) => e.kind == kind));
      if (parsed.nextToken.isEmpty || parsed.items.isEmpty) break;
      token = parsed.nextToken;
    }
    // Dart's sort isn't stable: fall back to the original index so entries
    // with the same (or missing) time added keep the server's order
    final indexed = [for (var i = 0; i < all.length; i++) (i, all[i])];
    indexed.sort((a, b) {
      final byTime = b.$2.addedAt.compareTo(a.$2.addedAt);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  // ---------------------------------------------------------------------------
  // Writing
  // ---------------------------------------------------------------------------

  @override
  Future<void> setTrackLiked(SpotifyTrack track, bool liked) => _write(
    CollectionCodec.setCollection,
    _uri(track.uri, 'track', track.id),
    liked,
  );

  @override
  Future<void> setAlbumSaved(SpotifyAlbum album, bool saved) => _write(
    CollectionCodec.setCollection,
    _uri(album.uri, 'album', album.id),
    saved,
  );

  @override
  Future<void> setArtistFollowed(SpotifyArtist artist, bool followed) => _write(
    CollectionCodec.setArtist,
    _uri(artist.uri, 'artist', artist.id),
    followed,
  );

  @override
  Future<List<EditablePlaylist>> fetchEditablePlaylists(
    SpotifyTrack track,
  ) async {
    if (!isSignedIn) return const [];
    try {
      return await _data.editablePlaylists(_uri(track.uri, 'track', track.id));
    } on LibrarySourceException {
      rethrow;
    } catch (e) {
      throw LibrarySourceException(
        '读取可添加的歌单失败：$e',
        null,
        LibraryErrorKind.readFailed,
        '$e',
      );
    }
  }

  @override
  Future<void> addTrackToPlaylist(
    String playlistUri,
    SpotifyTrack track,
  ) async {
    if (!isSignedIn) {
      throw const LibrarySourceException(
        '未登录，无法同步到 Spotify 账号',
        null,
        LibraryErrorKind.notSignedIn,
      );
    }
    try {
      await _data.addToPlaylist(playlistUri, [
        _uri(track.uri, 'track', track.id),
      ]);
    } catch (e) {
      throw LibrarySourceException(
        '添加到歌单失败：$e',
        null,
        LibraryErrorKind.writeFailed,
        '$e',
      );
    }
  }

  @override
  Future<void> setPlaylistSaved(SpotifyPlaylist playlist, bool saved) async {
    if (!_hasUsername) {
      throw const LibrarySourceException(
        '未登录，无法同步到 Spotify 账号',
        null,
        LibraryErrorKind.notSignedIn,
      );
    }
    var uri = _uri(playlist.uri, 'playlist', playlist.id);
    // Legacy forms like `spotify:user:x:playlist:ID`: if the ID itself is
    // valid, normalize to `spotify:playlist:ID`
    if (!_playlistUriRe.hasMatch(uri)) {
      final id = uri.split(':').last;
      if (_playlistUriRe.hasMatch('spotify:playlist:$id')) {
        uri = 'spotify:playlist:$id';
      }
    }
    // Still not a Spotify playlist URI (a broken ID from a backup / an ID from
    // elsewhere): don't send the request, the server would only reply 400
    if (!_playlistUriRe.hasMatch(uri)) {
      throw LibrarySourceException(
        '歌单链接无效，无法加入音乐库',
        null,
        LibraryErrorKind.writeFailed,
        '不是有效的 Spotify 歌单：${uri.length > 64 ? '${uri.substring(0, 64)}…' : uri}',
        LibraryWriteStep.saveToLibrary,
      );
    }
    await _rootlistChanges(
      saved ? LibraryWriteStep.saveToLibrary : null,
      saved
          ? {
              'kind': 'ADD',
              'add': {
                'addFirst': true,
                'items': [_rootlistItem(uri)],
              },
            }
          : {
              'kind': 'REM',
              'rem': {
                'itemsAsKey': true,
                'items': [
                  {'uri': uri},
                ],
              },
            },
    );
  }

  /// Number of tracks written to a new playlist per request (same as the Web
  /// API's per-request limit).
  static const int _addBatch = 100;

  @override
  Future<String> createPlaylist(String name, List<SpotifyTrack> tracks) async {
    if (!_hasUsername) {
      throw const LibrarySourceException(
        '未登录，无法同步到 Spotify 账号',
        null,
        LibraryErrorKind.notSignedIn,
      );
    }
    final res = await _client.post(
      Uri.parse('$_spclient/playlist/v2/playlist'),
      headers: {
        ...await _headers(),
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      // Same as what the web app's createPlaylist sends: empty-valued fields
      // (empty arrays / false) are omitted, and info isn't sent
      body: jsonEncode({
        'ops': [
          {
            'kind': 'UPDATE_LIST_ATTRIBUTES',
            'updateListAttributes': {
              'newAttributes': {
                'values': {'name': name},
              },
            },
          },
        ],
      }),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw LibrarySourceException(
        '新建歌单失败',
        res.statusCode,
        LibraryErrorKind.writeFailed,
        httpErrorDetail(res),
        LibraryWriteStep.createPlaylist,
      );
    }
    final String uri;
    try {
      uri =
          (jsonDecode(utf8.decode(res.bodyBytes))
                  as Map<String, dynamic>)['uri']
              as String;
    } catch (e) {
      throw LibrarySourceException(
        '新建歌单返回格式异常：$e',
        null,
        LibraryErrorKind.badResponse,
        '$e',
        LibraryWriteStep.createPlaylist,
      );
    }
    await _rootlistChanges(LibraryWriteStep.addNewToLibrary, {
      'kind': 'ADD',
      'add': {
        'addFirst': true,
        'items': [_rootlistItem(uri)],
      },
    });
    final uris = [for (final t in tracks) ?_trackUri(t)];
    try {
      for (var i = 0; i < uris.length; i += _addBatch) {
        await _data.addToPlaylist(
          uri,
          uris.sublist(i, min(i + _addBatch, uris.length)),
        );
      }
    } catch (e) {
      throw LibrarySourceException(
        '歌单已建好，但写入曲目失败：$e',
        null,
        LibraryErrorKind.partialWrite,
        '$e',
        LibraryWriteStep.addTracks,
      );
    }
    return uri;
  }

  /// A rootlist entry. The web app's ListChanges serialization drops empty
  /// arrays, false and empty bytes, so the only attribute sent is timestamp
  /// (formatAttributes / availableSignals don't appear when empty).
  static Map<String, Object> _rootlistItem(String uri) => {
    'uri': uri,
    'attributes': {
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    },
  };

  /// A valid playlist URI: `spotify:playlist:` + 22 base62 characters.
  static final RegExp _playlistUriRe = RegExp(
    r'^spotify:playlist:[0-9A-Za-z]{22}$',
  );

  /// Spotify URI of a track / episode; null for local files etc.
  static String? _trackUri(SpotifyTrack t) {
    final uri = t.uri.isNotEmpty
        ? t.uri
        : (t.id.isEmpty ? '' : 'spotify:track:${t.id}');
    return uri.startsWith('spotify:track:') ||
            uri.startsWith('spotify:episode:')
        ? uri
        : null;
  }

  /// Makes one change to the library (ADD / REM), with the same request body
  /// the web app's RootlistAPI.add / remove sends: adding / removing by
  /// entry URI needs no baseRevision, and wantResultingRevisions /
  /// wantSyncResult / nonces are defaults the web app doesn't send.
  Future<void> _rootlistChanges(
    LibraryWriteStep? step,
    Map<String, Object> op,
  ) async {
    final headers = await _headers();
    final desktop =
        headers['app-platform'] == SpotifyAuthConstants.desktopPlatform;
    final res = await _client.post(
      Uri.parse(
        '$_spclient/playlist/v2/user/${Uri.encodeComponent(_username())}/rootlist/changes',
      ),
      headers: {
        ...headers,
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'deltas': [
          {
            'ops': [op],
            'info': {
              'source': {'client': desktop ? 'CLIENT' : 'WEBPLAYER'},
            },
          },
        ],
      }),
    );
    final status = res.statusCode;
    if (status < 200 || status >= 300) {
      throw LibrarySourceException(
        step == LibraryWriteStep.addNewToLibrary
            ? '歌单已建好，但加入音乐库失败'
            : '同步歌单到音乐库失败',
        status,
        LibraryErrorKind.writeFailed,
        httpErrorDetail(res),
        step,
      );
    }
  }

  Future<void> _write(String set, String uri, bool added) async {
    if (!isSignedIn) {
      throw const LibrarySourceException(
        '未登录，无法同步到 Spotify 账号',
        null,
        LibraryErrorKind.notSignedIn,
      );
    }
    try {
      if (added) {
        await _data.addToLibrary([uri]);
      } else {
        await _data.removeFromLibrary([uri]);
      }
      return;
    } catch (_) {
      if (!_hasUsername) rethrow;
    }
    final res = await _client.post(
      Uri.parse('$_spclient/collection/v2/write'),
      headers: {
        ...await _headers(),
        'Content-Type': CollectionCodec.contentType,
        'Accept': CollectionCodec.contentType,
      },
      body: CollectionCodec.encodeWriteRequest(
        username: _username(),
        set: set,
        uri: uri,
        added: added,
        now: DateTime.now(),
        clientUpdateId: _clientUpdateId(),
      ),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw LibrarySourceException(
        '同步收藏失败',
        res.statusCode,
        LibraryErrorKind.writeFailed,
      );
    }
  }

  /// Builds the uri from the id when the entity lacks one.
  static String _uri(String uri, String kind, String id) =>
      uri.isNotEmpty ? uri : 'spotify:$kind:$id';

  static String _clientUpdateId() {
    final rnd = Random.secure();
    return [
      for (var i = 0; i < 8; i++)
        rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  // ---------------------------------------------------------------------------
  // Utilities
  // ---------------------------------------------------------------------------

  /// Runs [fn] on each of [items] with limited concurrency, keeping input
  /// order; items that throw are dropped (the rest are returned as usual).
  ///
  /// When [fn] returns a nullable type, items that return null are kept as
  /// null, and the caller filters with `whereType`.
  static Future<List<R>> _pooled<T, R>(
    List<T> items,
    int concurrency,
    Future<R> Function(T item) fn,
  ) async {
    final results = List<R?>.filled(items.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        final index = next++;
        try {
          results[index] = await fn(items[index]);
        } catch (_) {
          // A single item failing doesn't affect the others
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < concurrency && i < items.length; i++) worker(),
    ]);
    return results.whereType<R>().toList();
  }
}

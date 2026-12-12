import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../core/constants/spotify_endpoints.dart';
import '../../core/rust_core.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../rust_backend_bridge.dart';
import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/editable_playlist.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../pathfinder/desktop_data_source.dart';
import 'collection_codec.dart';
import 'http_error_detail.dart';
import 'library_source.dart';
import 'rootlist_parser.dart';

/// 桌面版会话的媒体库：与官方桌面客户端相同的内部接口。
///
/// - 已点赞歌曲 / 收藏专辑 / 关注艺人：spclient `collection/v2/paging`（protobuf 分页，只含 URI 与时间），
///   再用 Pathfinder `decorateContextTracks`（曲目）/ `getAlbum`（专辑）/ `queryArtistOverview`（艺人）补全详情，
///   补全请求限并发，且只取最新的 N 条（见各 `*Limit`），避免媒体库很大时一次性打出数百请求；
/// - 歌单：spclient `playlist/v2/user/{username}/rootlist`（JSON），缺名称 / 封面的条目再查一次歌单概要；
/// - 写入（点赞 / 收藏 / 关注）：`collection/v2/write`；
/// - 歌单进出音乐库：`playlist/v2/user/{username}/rootlist/changes`（ADD / REM），新建歌单
///   `POST playlist/v2/playlist` 后加到 rootlist 最前、再用 Pathfinder `addToPlaylist` 写曲目——
///   与 open.spotify.com 相同（它的 `addToLibrary` mutation 不接受歌单 URI）。
class DesktopLibrarySource implements LibrarySource {
  static const String _spclient = SpotifyEndpoints.defaultSpClientBase;

  /// 分页单页条数与最大页数（300 × 50 = 15000 条封顶）。
  static const int _pageSize = 300;
  static const int _maxPages = 50;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;
  final DesktopDataSource _data;
  final String Function() _username;
  final bool Function() _signedIn;

  /// 补全详情的条数上限（取最新的 N 条；为 null 时读取全部已分页条目）。
  final int? trackLimit;
  final int albumLimit;
  final int artistLimit;
  final int playlistLimit;
  final bool useRustBackend;

  DesktopLibrarySource({
    required this._client,
    required this._headers,
    required this._data,
    required this._username,
    required this._signedIn,
    this.trackLimit,
    this.albumLimit = 100,
    this.artistLimit = 60,
    this.playlistLimit = 300,
    this.useRustBackend = false,
  });

  @override
  bool get isSignedIn => _signedIn();

  bool get _hasUsername => _signedIn() && _username().isNotEmpty;

  @override
  String get accountId => _username();

  // ---------------------------------------------------------------------------
  // 读取
  // ---------------------------------------------------------------------------

  @override
  Future<List<SpotifyTrack>> fetchLikedTracks() async {
    if (!isSignedIn) return const [];
    final limit = trackLimit;
    if (_hasUsername) {
      try {
        final entries = await _collection(CollectionCodec.setCollection, 'track');
        if (entries.isNotEmpty) {
          final kept = limit == null ? entries : entries.take(limit).toList();
          // 必须完整：缺批次的列表会覆盖缓存，播放时到这一截末尾就回绕到歌单开头。
          // 失败时抛出，媒体库保留上次的缓存并记下错误。
          final tracks = await _data.tracksByUris([for (final e in kept) e.uri], complete: true);
          // 收藏条目的 added_at 是秒；补全后的曲目按 id 对回去
          final addedAt = {
            for (final e in kept)
              if (e.addedAt > 0) e.id: DateTime.fromMillisecondsSinceEpoch(e.addedAt * 1000),
          };
          return [for (final t in tracks) t.copyWith(addedAt: addedAt[t.id])];
        }
      } catch (e) {
        // collection/v2 不可用或返回空时回退到 Pathfinder fetchLibraryTracks（与 open.spotify.com 一致）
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
    final entries = (await _collection(CollectionCodec.setCollection, 'album')).take(albumLimit).toList();
    final albums = await _pooled(entries, 4, (e) async => (await _data.albumPage(e.id))?.album);
    return albums.whereType<SpotifyAlbum>().toList();
  }

  @override
  Future<List<SpotifyArtist>> fetchArtists() async {
    if (!_hasUsername) return const [];
    final entries = (await _collection(CollectionCodec.setArtist, 'artist')).take(artistLimit).toList();
    final artists = await _pooled(entries, 3, (e) async => (await _data.artistPage(e.id))?.artist);
    return artists.whereType<SpotifyArtist>().toList();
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
    if (playlists == null) {
      final res = await _client.get(
        Uri.parse(
          '$_spclient/playlist/v2/user/${Uri.encodeComponent(user)}/rootlist'
          '?decorate=revision,attributes,length,owner&from=0&length=$playlistLimit',
        ),
        headers: await _headers(),
      );
      if (res.statusCode != 200) {
        throw LibrarySourceException('读取歌单失败', res.statusCode, LibraryErrorKind.readFailed);
      }

      final Map<String, dynamic> json;
      try {
        json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      } catch (e) {
        throw LibrarySourceException('歌单数据格式异常：$e', null, LibraryErrorKind.badResponse, '$e');
      }
      playlists = RootlistParser.parse(json);
    }

    // rootlist 未带元数据（名称为空）的条目补查概要；仍无封面（未设置封面的自建歌单）
    // 用前几首曲目的专辑封面拼四宫格。任一步失败都保留原条目，UI 显示「未命名」/ 占位图标
    return _pooled(playlists, 4, (p) async {
      var result = p;
      try {
        if (result.name.isEmpty) result = await _data.playlistSummary(p.id) ?? result;
        if (result.images.isEmpty) {
          final cover = await _data.playlistMosaic(p.id);
          if (cover.isNotEmpty) result = result.copyWith(images: cover);
        }
      } catch (_) {
        // 封面 / 名称只是装饰，失败不影响歌单列表
      }
      return result;
    });
  }

  /// 分页读取集合 [set]，只保留 [kind] 类型条目，按加入时间从新到旧排序。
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
        // 回退到 Dart 实现（例如需要 Dart 网关/会话钩子的环境）
      }
    }
    final all = <CollectionEntry>[];
    var token = '';
    for (var page = 0; page < _maxPages; page++) {
      final res = await _client.post(
        Uri.parse('$_spclient/collection/v2/paging'),
        headers: {
          ...await _headers(),
          'Content-Type': CollectionCodec.contentType,
          'Accept': CollectionCodec.contentType,
        },
        body: CollectionCodec.encodePageRequest(username: user, set: set, token: token, limit: _pageSize),
      );
      if (res.statusCode != 200) throw LibrarySourceException('读取收藏失败', res.statusCode, LibraryErrorKind.readFailed);
      final parsed = CollectionCodec.decodePage(res.bodyBytes);
      all.addAll(parsed.items.where((e) => e.kind == kind));
      if (parsed.nextToken.isEmpty || parsed.items.isEmpty) break;
      token = parsed.nextToken;
    }
    // Dart 的 sort 不稳定：用原始下标兜底，加入时间相同（或缺失）时保持服务端顺序
    final indexed = [for (var i = 0; i < all.length; i++) (i, all[i])];
    indexed.sort((a, b) {
      final byTime = b.$2.addedAt.compareTo(a.$2.addedAt);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  // ---------------------------------------------------------------------------
  // 写入
  // ---------------------------------------------------------------------------

  @override
  Future<void> setTrackLiked(SpotifyTrack track, bool liked) =>
      _write(CollectionCodec.setCollection, _uri(track.uri, 'track', track.id), liked);

  @override
  Future<void> setAlbumSaved(SpotifyAlbum album, bool saved) =>
      _write(CollectionCodec.setCollection, _uri(album.uri, 'album', album.id), saved);

  @override
  Future<void> setArtistFollowed(SpotifyArtist artist, bool followed) =>
      _write(CollectionCodec.setArtist, _uri(artist.uri, 'artist', artist.id), followed);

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
      throw LibrarySourceException('读取可添加的歌单失败：$e', null, LibraryErrorKind.readFailed, '$e');
    }
  }

  @override
  Future<void> addTrackToPlaylist(String playlistUri, SpotifyTrack track) async {
    if (!isSignedIn) throw const LibrarySourceException('未登录，无法同步到 Spotify 账号', null, LibraryErrorKind.notSignedIn);
    try {
      await _data.addToPlaylist(playlistUri, [
        _uri(track.uri, 'track', track.id),
      ]);
    } catch (e) {
      throw LibrarySourceException('添加到歌单失败：$e', null, LibraryErrorKind.writeFailed, '$e');
    }
  }

  @override
  Future<void> setPlaylistSaved(SpotifyPlaylist playlist, bool saved) async {
    if (!_hasUsername) throw const LibrarySourceException('未登录，无法同步到 Spotify 账号', null, LibraryErrorKind.notSignedIn);
    var uri = _uri(playlist.uri, 'playlist', playlist.id);
    // 旧式 `spotify:user:x:playlist:ID` 等写法：ID 本身有效就规范成 `spotify:playlist:ID`
    if (!_playlistUriRe.hasMatch(uri)) {
      final id = uri.split(':').last;
      if (_playlistUriRe.hasMatch('spotify:playlist:$id')) uri = 'spotify:playlist:$id';
    }
    // 仍不是 Spotify 歌单 URI（备份里的残缺 / 其他来源的 ID）就不发请求：服务端只会回 400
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

  /// 每次往新歌单写入的曲目数（与 Web API 单次上限一致）。
  static const int _addBatch = 100;

  @override
  Future<String> createPlaylist(String name, List<SpotifyTrack> tracks) async {
    if (!_hasUsername) throw const LibrarySourceException('未登录，无法同步到 Spotify 账号', null, LibraryErrorKind.notSignedIn);
    final res = await _client.post(
      Uri.parse('$_spclient/playlist/v2/playlist'),
      headers: {...await _headers(), 'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: jsonEncode({
        'ops': [
          {
            'kind': 'UPDATE_LIST_ATTRIBUTES',
            'updateListAttributes': {
              'newAttributes': {
                'values': {'name': name, 'formatAttributes': []},
                'noValue': [],
              },
            },
          },
        ],
        'info': _changeInfo,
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
      uri = (jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>)['uri'] as String;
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
    final uris = [
      for (final t in tracks)
        if (_trackUri(t) case final u?) u,
    ];
    try {
      for (var i = 0; i < uris.length; i += _addBatch) {
        await _data.addToPlaylist(uri, uris.sublist(i, min(i + _addBatch, uris.length)));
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

  static const Map<String, Object> _changeInfo = {
    'source': {'client': 'WEBPLAYER'},
  };

  /// rootlist 条目。属性只带 ItemAttributes 里确定存在的字段：多出的空字段对服务端没有意义，
  /// 而它按 protobuf JSON 解析，不认识的字段会被整条拒掉（400）。
  static Map<String, Object> _rootlistItem(String uri) => {
    'uri': uri,
    'attributes': {
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
      'formatAttributes': [],
    },
  };

  /// 合法的歌单 URI：`spotify:playlist:` + 22 位 base62。
  static final RegExp _playlistUriRe = RegExp(r'^spotify:playlist:[0-9A-Za-z]{22}$');

  /// 曲目 / 单集的 Spotify URI；本地文件等返回 null。
  static String? _trackUri(SpotifyTrack t) {
    final uri = t.uri.isNotEmpty ? t.uri : (t.id.isEmpty ? '' : 'spotify:track:${t.id}');
    return uri.startsWith('spotify:track:') || uri.startsWith('spotify:episode:') ? uri : null;
  }

  String get _rootlistBase => '$_spclient/playlist/v2/user/${Uri.encodeComponent(_username())}/rootlist';

  /// 音乐库（rootlist）当前的修订号；改动请求以它为 baseRevision，与官方客户端一样。
  /// 读不到时返回 null（照旧不带 baseRevision 发送）。
  Future<String?> _rootlistRevision() async {
    try {
      final res = await _client.get(
        Uri.parse('$_rootlistBase?decorate=revision&from=0&length=1'),
        headers: {...await _headers(), 'Accept': 'application/json'},
      );
      if (res.statusCode != 200) return null;
      final revision = (jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>)['revision'];
      return revision is String && revision.isNotEmpty ? revision : null;
    } catch (_) {
      return null;
    }
  }

  /// 对音乐库做一次改动（ADD / REM）。先读修订号作 baseRevision；
  /// 修订号过期（409，期间别的设备改过音乐库）时重读一次再试。
  Future<void> _rootlistChanges(LibraryWriteStep? step, Map<String, Object> op) async {
    http.Response? res;
    for (var attempt = 0; attempt < 2; attempt++) {
      final revision = await _rootlistRevision();
      res = await _client.post(
        Uri.parse('$_rootlistBase/changes'),
        headers: {...await _headers(), 'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode({
          'baseRevision': ?revision,
          'deltas': [
            {
              'ops': [op],
              'info': _changeInfo,
            },
          ],
          'wantResultingRevisions': false,
          'wantSyncResult': false,
          'nonces': [],
        }),
      );
      if (res.statusCode != 409) break;
    }
    final status = res!.statusCode;
    if (status < 200 || status >= 300) {
      throw LibrarySourceException(
        step == LibraryWriteStep.addNewToLibrary ? '歌单已建好，但加入音乐库失败' : '同步歌单到音乐库失败',
        status,
        LibraryErrorKind.writeFailed,
        httpErrorDetail(res),
        step,
      );
    }
  }

  Future<void> _write(String set, String uri, bool added) async {
    if (!isSignedIn) throw const LibrarySourceException('未登录，无法同步到 Spotify 账号', null, LibraryErrorKind.notSignedIn);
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
      throw LibrarySourceException('同步收藏失败', res.statusCode, LibraryErrorKind.writeFailed);
    }
  }

  /// 实体缺 uri 时由 id 拼出。
  static String _uri(String uri, String kind, String id) => uri.isNotEmpty ? uri : 'spotify:$kind:$id';

  static String _clientUpdateId() {
    final rnd = Random.secure();
    return [for (var i = 0; i < 8; i++) rnd.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  // ---------------------------------------------------------------------------
  // 工具
  // ---------------------------------------------------------------------------

  /// 限并发地对 [items] 逐项执行 [fn]，保持输入顺序；抛错的单项被丢弃（其余照常返回）。
  ///
  /// [fn] 返回可空类型时，返回 null 的项会保留为 null，调用方自行 `whereType` 过滤。
  static Future<List<R>> _pooled<T, R>(List<T> items, int concurrency, Future<R> Function(T item) fn) async {
    final results = List<R?>.filled(items.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        final index = next++;
        try {
          results[index] = await fn(items[index]);
        } catch (_) {
          // 单项失败不影响其他项
        }
      }
    }

    await Future.wait([for (var i = 0; i < concurrency && i < items.length; i++) worker()]);
    return results.whereType<R>().toList();
  }
}

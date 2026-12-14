import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/editable_playlist.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import 'http_error_detail.dart';
import 'library_source.dart';

/// Library for non-desktop sessions (Login5 / developer app OAuth): the public
/// Web API (`/me/tracks`, `/me/albums`, `/me/following`, `/me/playlists`),
/// paged with the `next` cursor, with a cap on entries per type.
class WebApiLibrarySource implements LibrarySource {
  static const int _pageSize = 50;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;
  final String Function() _baseUrl;
  final String Function() _username;
  final bool Function() _signedIn;

  /// Maximum number of pages read per kind of data (50 entries/page).
  final int maxPages;

  WebApiLibrarySource({
    required this._client,
    required this._headers,
    required this._baseUrl,
    required this._username,
    required this._signedIn,
    this.maxPages = 300,
  });

  @override
  bool get isSignedIn => _signedIn();

  @override
  String get accountId => _username();

  // ---------------------------------------------------------------------------
  // Reading
  // ---------------------------------------------------------------------------

  @override
  Future<List<SpotifyTrack>> fetchLikedTracks() async {
    final items = await _pages(
      '/me/tracks?limit=$_pageSize',
      (json) => json['items'],
    );
    return [
      for (final item in items)
        if (item is Map<String, dynamic> &&
            item['track'] is Map<String, dynamic>)
          SpotifyTrack.fromJson(
            item['track'] as Map<String, dynamic>,
          ).copyWith(addedAt: SpotifyTrack.parseAddedAt(item['added_at'])),
    ];
  }

  @override
  Future<List<SpotifyAlbum>> fetchAlbums() async {
    final items = await _pages(
      '/me/albums?limit=$_pageSize',
      (json) => json['items'],
    );
    return [
      for (final item in items)
        if (item is Map<String, dynamic> &&
            item['album'] is Map<String, dynamic>)
          SpotifyAlbum.fromJson(item['album'] as Map<String, dynamic>),
    ];
  }

  @override
  Future<List<SpotifyArtist>> fetchArtists() async {
    // The followed-artists response is nested under the artists field, and
    // so is next
    final items = await _pages(
      '/me/following?type=artist&limit=$_pageSize',
      (json) => (json['artists'] as Map<String, dynamic>?)?['items'],
      nextOf: (json) =>
          (json['artists'] as Map<String, dynamic>?)?['next'] as String?,
    );
    return [
      for (final item in items)
        if (item is Map<String, dynamic>) SpotifyArtist.fromJson(item),
    ];
  }

  @override
  Future<List<SpotifyPlaylist>> fetchPlaylists() async {
    final items = await _pages(
      '/me/playlists?limit=$_pageSize',
      (json) => json['items'],
    );
    return [
      for (final item in items)
        if (item is Map<String, dynamic>) SpotifyPlaylist.fromJson(item),
    ];
  }

  /// Follows `next` links in order for up to [maxPages] pages and returns the
  /// merged entries.
  Future<List<Object?>> _pages(
    String firstPath,
    Object? Function(Map<String, dynamic> json) itemsOf, {
    String? Function(Map<String, dynamic> json)? nextOf,
  }) async {
    if (!isSignedIn) return const [];
    final result = <Object?>[];
    String? url = '${_baseUrl()}$firstPath';
    for (var page = 0; url != null && page < maxPages; page++) {
      final res = await _client.get(Uri.parse(url), headers: await _headers());
      if (res.statusCode != 200) {
        throw LibrarySourceException(
          '读取媒体库失败',
          res.statusCode,
          LibraryErrorKind.readFailed,
        );
      }
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is! Map<String, dynamic>) break;
      final items = itemsOf(json);
      if (items is List) result.addAll(items);
      url = nextOf != null ? nextOf(json) : json['next'] as String?;
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Writing
  // ---------------------------------------------------------------------------

  @override
  Future<void> setTrackLiked(SpotifyTrack track, bool liked) => _send(
    liked ? 'PUT' : 'DELETE',
    '/me/tracks',
    body: {
      'ids': [track.id],
    },
  );

  @override
  Future<void> setAlbumSaved(SpotifyAlbum album, bool saved) => _send(
    saved ? 'PUT' : 'DELETE',
    '/me/albums',
    body: {
      'ids': [album.id],
    },
  );

  @override
  Future<void> setArtistFollowed(SpotifyArtist artist, bool followed) => _send(
    followed ? 'PUT' : 'DELETE',
    '/me/following?type=artist&ids=${artist.id}',
  );

  /// The public Web API has no "editable" filter: takes playlists the user
  /// created plus collaborative ones. Whether the track is already included
  /// can't be checked here (always false).
  @override
  Future<List<EditablePlaylist>> fetchEditablePlaylists(
    SpotifyTrack track,
  ) async {
    final items = await _pages(
      '/me/playlists?limit=$_pageSize',
      (json) => json['items'],
    );
    final me = accountId;
    final result = <EditablePlaylist>[];
    for (final item in items) {
      if (item is! Map<String, dynamic>) continue;
      final owner = item['owner'];
      final own = owner is Map && me.isNotEmpty && owner['id'] == me;
      if (!own && item['collaborative'] != true) continue;
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      result.add(
        EditablePlaylist(
          uri: 'spotify:playlist:$id',
          name: item['name'] as String? ?? '',
          coverUrl: SpotifyPlaylist.fromJson(item).coverUrl,
        ),
      );
    }
    return result;
  }

  @override
  Future<void> addTrackToPlaylist(String playlistUri, SpotifyTrack track) =>
      _send(
        'POST',
        '/playlists/${Uri.encodeComponent(playlistUri.split(':').last)}/tracks',
        body: {
          'uris': [
            track.uri.isNotEmpty ? track.uri : 'spotify:track:${track.id}',
          ],
        },
      );

  @override
  Future<void> setPlaylistSaved(SpotifyPlaylist playlist, bool saved) => _send(
    saved ? 'PUT' : 'DELETE',
    '/playlists/${Uri.encodeComponent(playlist.id)}/followers',
  );

  @override
  Future<String> createPlaylist(String name, List<SpotifyTrack> tracks) async {
    final created = await _send(
      'POST',
      '/me/playlists',
      body: {'name': name, 'public': false},
    );
    final id = created is Map<String, dynamic> ? created['id'] : null;
    if (id is! String || id.isEmpty) {
      throw const LibrarySourceException(
        '新建歌单返回格式异常',
        null,
        LibraryErrorKind.badResponse,
      );
    }
    final uris = [
      for (final t in tracks)
        if ((t.uri.isNotEmpty
                ? t.uri
                : (t.id.isEmpty ? '' : 'spotify:track:${t.id}'))
            case final u
            when u.startsWith('spotify:track:') ||
                u.startsWith('spotify:episode:'))
          u,
    ];
    for (var i = 0; i < uris.length; i += 100) {
      await _send(
        'POST',
        '/playlists/${Uri.encodeComponent(id)}/tracks',
        body: {
          'uris': uris.sublist(
            i,
            i + 100 > uris.length ? uris.length : i + 100,
          ),
        },
      );
    }
    return 'spotify:playlist:$id';
  }

  /// Sends a write request; returns the parsed JSON response body (null when
  /// there is no body).
  Future<Object?> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    if (!isSignedIn) {
      throw const LibrarySourceException(
        '未登录，无法同步到 Spotify 账号',
        null,
        LibraryErrorKind.notSignedIn,
      );
    }
    final request = http.Request(method, Uri.parse('${_baseUrl()}$path'))
      ..headers.addAll(await _headers());
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final res = await http.Response.fromStream(await _client.send(request));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw LibrarySourceException(
        '同步收藏失败',
        res.statusCode,
        LibraryErrorKind.writeFailed,
        httpErrorDetail(res),
      );
    }
    if (res.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }
}

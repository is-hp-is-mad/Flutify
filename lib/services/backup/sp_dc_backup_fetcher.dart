import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../core/constants/spotify_endpoints.dart';
import '../../core/rust_core.dart';
import '../../l10n/app_locale.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../src/rust/api/backup.dart' as rust;
import '../auth/account_profile_service.dart';
import '../auth/client_profile.dart';
import '../auth/web_token_service.dart';
import '../library/collection_codec.dart';
import '../library/rootlist_parser.dart';
import '../network/http2_client.dart';
import '../pathfinder/pathfinder_client.dart';
import '../pathfinder/pathfinder_operations.dart';
import '../pathfinder/pathfinder_parsers.dart';
import '../rust_backend_bridge.dart';
import '../spotify_api_service.dart';
import 'backup_models.dart';

/// Reads the backup account's unique identifiers (email / username ID), its
/// liked songs and its playlist tracks.
///
/// In production, Rust (`backup_backend`) does the whole fetch with the
/// backup account's own session; the Dart implementation below is used when a
/// custom http.Client is injected (tests) or a self-hosted gateway is needed.
class SpDcBackupFetcher {
  static const String _spclient = SpotifyEndpoints.defaultSpClientBase;
  static const int _pageSize = 300;
  static const int _maxPages = 50;
  static const int _playlistLimit = 300;
  static const int _maxPlaylistsWithTracks = 30;

  final http.Client _client;
  final String _baseUrl;
  final SpotifyApiService? _apiService;
  final bool _useRustBackend;

  SpDcBackupFetcher({
    http.Client? client,
    this._baseUrl = SpotifyEndpoints.defaultWebApiBase,
    this._apiService,
    bool? useRustBackend,
  }) : _client = client ?? appHttpClient(),
       _useRustBackend = useRustBackend ?? client == null;

  static const String _missingIdMessage = '无法读取备份账号的唯一识别符，请确认已在 WebView 中完成登录';

  Future<BackupAccountSnapshot> fetchWithSession(
    BackupSessionCredentials session,
  ) async {
    if (_useRustBackend && RustCore.ready) {
      final proxy = await RustBackendBridge.proxyForUrl('$_spclient/');
      if (proxy != null) return _fetchWithRust(session, proxy);
    }
    return _fetchWithDart(session);
  }

  /// Opens a reader for single playlists with this account's own session,
  /// falling back to the account signed in on this device (see
  /// [BackupPlaylistReader]). Used for the playlists that
  /// [fetchWithSession] only listed.
  Future<BackupPlaylistReader> openPlaylistReader(
    BackupSessionCredentials session,
  ) async {
    var token = '';
    // The stored page token has usually expired by now, so a fresh one comes
    // first
    if (session.spDc.trim().isNotEmpty) {
      try {
        final minted = await WebTokenService.mintTokenForSpDc(
          session.spDc.trim(),
          client: _useRustBackend ? null : _client,
        );
        token = minted.token;
      } catch (_) {}
    }
    if (token.isEmpty) token = session.accessToken.trim();
    final headers = _headersFor(token, session.clientToken.trim());
    return (playlist) => _fetchSingleSpClientPlaylist(playlist, headers);
  }

  static Map<String, String> _headersFor(String token, String clientToken) => {
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    if (clientToken.isNotEmpty) 'client-token': clientToken,
    'Accept': 'application/json',
    'Accept-Language': AppLocale.spotifyLanguage,
    'User-Agent': SpotifyClientProfile.web.userAgent,
    ...SpotifyClientProfile.web.headers,
  };

  Future<BackupAccountSnapshot> _fetchWithRust(
    BackupSessionCredentials session,
    String proxy,
  ) async {
    final rust.RustBackupSnapshotDto dto;
    try {
      dto = await rust.rustBackupFetchSnapshot(
        request: rust.RustBackupFetchRequest(
          spDc: session.spDc.trim(),
          accessToken: session.accessToken.trim(),
          clientToken: session.clientToken.trim(),
          userId: session.userId.trim(),
          email: session.email.trim(),
          displayName: session.displayName.trim(),
          avatarUrl: session.avatarUrl.trim(),
          spclientBase: _spclient,
          webApiBase: _baseUrl,
          profileAttributesHash:
              PathfinderOperation.profileAttributes.sha256Hash,
          decorateHash: PathfinderOperation.decorateContextTracks.sha256Hash,
          libraryTracksHash: PathfinderOperation.fetchLibraryTracks.sha256Hash,
          useMainSession: _apiService?.isConfigured ?? false,
          proxy: proxy,
        ),
      );
    } catch (_) {
      // Rust only fails when it can't get a token / unique identifier, which
      // matches the errors of the Dart implementation
      throw StateError(_missingIdMessage);
    }
    return BackupAccountSnapshot(
      id: dto.id,
      email: dto.email,
      displayName: dto.displayName,
      avatarUrl: dto.avatarUrl,
      likedTracks: [
        for (final t in dto.likedTracks) RustBackendBridge.trackFromDto(t),
      ],
      playlists: [
        for (final p in dto.playlists) RustBackendBridge.playlistFromDto(p),
      ],
    );
  }

  Future<BackupAccountSnapshot> _fetchWithDart(
    BackupSessionCredentials session,
  ) async {
    var token = session.accessToken.trim();
    final clientToken = session.clientToken.trim();
    var id = session.userId.trim();
    var email = session.email.trim();
    var displayName = session.displayName.trim();
    var avatarUrl = session.avatarUrl.trim();

    // If a background refresh or an old persisted record has no page token
    // yet, exchange the saved sp_dc for a session token
    if (token.isEmpty && session.spDc.trim().isNotEmpty) {
      try {
        final minted = await WebTokenService.mintTokenForSpDc(
          session.spDc.trim(),
          client: _client,
        );
        token = minted.token;
      } catch (_) {}
    }

    var headers = _headersFor(token, clientToken);

    // 1. Read the unique identifiers (email + unique username id): prefer
    // Pathfinder profileAttributes, then /v1/me, and finally APWelcome
    if (token.isNotEmpty &&
        (id.isEmpty || displayName.isEmpty || avatarUrl.isEmpty)) {
      final webProfile = await AccountProfileService(
        _client,
      ).fetchProfileAttributes(accessToken: token, clientToken: clientToken);
      if (webProfile != null) {
        if (id.isEmpty && webProfile.id.isNotEmpty) id = webProfile.id;
        if (displayName.isEmpty && webProfile.displayName.isNotEmpty) {
          displayName = webProfile.displayName;
        }
        if (avatarUrl.isEmpty && webProfile.avatarUrl.isNotEmpty) {
          avatarUrl = webProfile.avatarUrl;
        }
      }
    }

    if (token.isNotEmpty && (id.isEmpty || email.isEmpty)) {
      try {
        final me = await _getJson('$_baseUrl/me', headers);
        final meId = (me['id'] as String? ?? '').trim();
        final meEmail = (me['email'] as String? ?? '').trim();
        final meName = (me['display_name'] as String? ?? '').trim();
        if (meId.isNotEmpty) id = meId;
        if (meEmail.isNotEmpty) email = meEmail;
        if (meName.isNotEmpty && displayName.isEmpty) displayName = meName;
        final images = me['images'];
        if (avatarUrl.isEmpty &&
            images is List &&
            images.isNotEmpty &&
            images.first is Map<String, dynamic>) {
          avatarUrl =
              (images.first as Map<String, dynamic>)['url'] as String? ?? '';
        }
      } catch (_) {}
    }

    if (id.isEmpty && email.isNotEmpty) {
      id = email;
    }
    if (id.isEmpty) {
      throw StateError(_missingIdMessage);
    }
    if (displayName.isEmpty) {
      displayName = email.isNotEmpty ? email : id;
    }

    // 2. Read the liked songs (collection/v2/paging gives the track URIs, then
    // the main session's getTracksByUris fills in the details)
    List<SpotifyTrack> likedTracks = const [];
    if (token.isNotEmpty) {
      likedTracks = await _fetchSpClientLikedTracks(id, headers);
      if (likedTracks.isEmpty && session.spDc.trim().isNotEmpty) {
        try {
          final refreshed = await WebTokenService.mintTokenForSpDc(
            session.spDc.trim(),
            client: _client,
          );
          if (refreshed.token.isNotEmpty && refreshed.token != token) {
            token = refreshed.token;
            headers = _headersFor(token, clientToken);
            likedTracks = await _fetchSpClientLikedTracks(id, headers);
          }
        } catch (_) {}
      }
      if (likedTracks.isEmpty) {
        likedTracks = await _fetchPathfinderLikedTracks(headers);
      }
      if (likedTracks.isEmpty) {
        likedTracks = await _fetchWebApiLikedTracks(headers);
      }
    }

    // 3. Read saved playlists (rootlist gives the playlist IDs, then fetch the
    // tracks with this account's session or the shared-playlist API
    // getPlaylist)
    List<SpotifyPlaylist> playlists = const [];
    if (token.isNotEmpty) {
      playlists = await _fetchSpClientPlaylists(id, headers);
      if (playlists.isEmpty) {
        playlists = await _fetchWebApiPlaylists(headers);
      }
    }

    return BackupAccountSnapshot(
      id: id,
      email: email,
      displayName: displayName,
      avatarUrl: avatarUrl,
      likedTracks: likedTracks,
      playlists: playlists,
    );
  }

  Future<BackupAccountSnapshot> fetch(String spDc) =>
      fetchWithSession(BackupSessionCredentials(spDc: spDc));

  Future<List<SpotifyTrack>> _resolveTrackUris(
    List<String> uris,
    Map<String, DateTime?> addedAtByIdOrUri,
    Map<String, String> headers,
  ) async {
    if (uris.isEmpty) return const [];
    final api = _apiService;
    if (api != null && api.isConfigured) {
      final tracks = await api.getTracksByUris(uris);
      if (tracks.isNotEmpty) {
        return [
          for (final t in tracks)
            t.copyWith(
              addedAt: addedAtByIdOrUri[t.id] ?? addedAtByIdOrUri[t.uri],
            ),
        ];
      }
    }
    // Fallback 1: fill in with the backup account's own Pathfinder
    // decorateContextTracks
    try {
      final pathfinder = PathfinderClient(
        _client,
        headers: () async => headers,
      );
      final resolved = <SpotifyTrack>[];
      for (var i = 0; i < uris.length; i += 50) {
        final batch = uris.sublist(i, min(i + 50, uris.length));
        final data = await pathfinder.query(
          PathfinderOperation.decorateContextTracks,
          {'uris': batch},
        );
        for (final t in PathfinderParsers.decoratedTracks(data)) {
          resolved.add(
            t.copyWith(
              addedAt: addedAtByIdOrUri[t.id] ?? addedAtByIdOrUri[t.uri],
            ),
          );
        }
      }
      if (resolved.isNotEmpty) return resolved;
    } catch (_) {}

    final ids = [
      for (final u in uris)
        if (u.startsWith('spotify:track:'))
          u.substring('spotify:track:'.length),
    ];
    final resolved = <SpotifyTrack>[];
    for (var i = 0; i < ids.length; i += 50) {
      final batch = ids.sublist(i, min(i + 50, ids.length)).join(',');
      try {
        final json = await _getJson('$_baseUrl/tracks?ids=$batch', headers);
        final list = json['tracks'];
        if (list is List) {
          for (final item in list.whereType<Map<String, dynamic>>()) {
            final track = SpotifyTrack.fromJson(item);
            resolved.add(
              track.copyWith(
                addedAt:
                    addedAtByIdOrUri[track.id] ?? addedAtByIdOrUri[track.uri],
              ),
            );
          }
        }
      } catch (_) {}
    }
    return resolved;
  }

  Future<List<SpotifyTrack>> _fetchSpClientLikedTracks(
    String user,
    Map<String, String> headers,
  ) async {
    try {
      final all = <CollectionEntry>[];
      var pageToken = '';
      for (var page = 0; page < _maxPages; page++) {
        final res = await _client.post(
          Uri.parse('$_spclient/collection/v2/paging'),
          headers: {
            ...headers,
            'Content-Type': CollectionCodec.contentType,
            'Accept': CollectionCodec.contentType,
          },
          body: CollectionCodec.encodePageRequest(
            username: user,
            set: CollectionCodec.setCollection,
            token: pageToken,
            limit: _pageSize,
          ),
        );
        if (res.statusCode != 200) break;
        final parsed = CollectionCodec.decodePage(res.bodyBytes);
        all.addAll(parsed.items.where((e) => e.kind == 'track'));
        if (parsed.nextToken.isEmpty || parsed.items.isEmpty) break;
        pageToken = parsed.nextToken;
      }
      if (all.isEmpty) return const [];
      final uris = [for (final e in all) e.uri];
      final addedAt = <String, DateTime?>{
        for (final e in all)
          if (e.addedAt > 0)
            e.id: DateTime.fromMillisecondsSinceEpoch(e.addedAt * 1000),
      };
      return await _resolveTrackUris(uris, addedAt, headers);
    } catch (_) {
      return const [];
    }
  }

  /// One page of a playlist; null when the server refuses it.
  Future<Map<String, dynamic>?> _playlistPage(
    String id,
    int offset,
    Map<String, String> headers,
  ) async {
    final res = await _client.get(
      Uri.parse(
        '$_spclient/playlist/v2/playlist/${Uri.encodeComponent(id)}'
        '?decorate=attributes,length,owner&from=$offset&length=$_playlistLimit',
      ),
      headers: headers,
    );
    if (res.statusCode != 200) return null;
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  static int _itemCount(Map<String, dynamic> page) {
    final contents = page['contents'];
    final items = contents is Map<String, dynamic> ? contents['items'] : null;
    return items is List ? items.length : 0;
  }

  Future<SpotifyPlaylist?> _fetchSingleSpClientPlaylist(
    SpotifyPlaylist base,
    Map<String, String> headers,
  ) async {
    // 1) First read playlist/v2/playlist/{id} with the backup account's own
    // token (supports that account's personal Summer Mix / radio and private
    // playlists)
    try {
      final data = await _playlistPage(base.id, 0, headers);
      final parsed = data == null
          ? null
          : PathfinderParsers.playlistV2(base.id, data);
      if (data != null && parsed != null) {
        final uris = [...parsed.trackUris];
        final addedAt = {...parsed.addedAt};
        // Long playlists come in pages. A page that can't be read fails the
        // whole playlist: half of it must not replace a complete backup
        var offset = _itemCount(data);
        while (offset > 0 && offset < parsed.playlist.totalTracks) {
          final page = await _playlistPage(base.id, offset, headers);
          final count = page == null ? 0 : _itemCount(page);
          final next = page == null
              ? null
              : PathfinderParsers.playlistV2(base.id, {
                  ...page,
                  'attributes': data['attributes'],
                });
          if (count == 0 || next == null) {
            throw const FormatException('Playlist page missing');
          }
          uris.addAll(next.trackUris);
          for (final entry in next.addedAt.entries) {
            addedAt.putIfAbsent(entry.key, () => entry.value);
          }
          offset += count;
        }
        if (uris.isNotEmpty) {
          final tracks = await _resolveTrackUris(uris, addedAt, headers);
          // Details come in batches, and a failed batch is skipped: a big gap
          // is not the playlist's real content
          if (tracks.length < uris.length * 0.8) {
            throw const FormatException('Playlist tracks incomplete');
          }
          if (tracks.isNotEmpty) {
            return parsed.playlist.copyWith(
              name: parsed.playlist.name.isNotEmpty
                  ? parsed.playlist.name
                  : base.name,
              images: parsed.playlist.images.isNotEmpty
                  ? parsed.playlist.images
                  : base.images,
              tracks: tracks,
              totalTracks: tracks.length,
            );
          }
        }
      }
    } catch (_) {}

    // 2) Fallback: fetch by playlist ID via the shared-playlist API
    // (SpotifyApiService.getPlaylist)
    final api = _apiService;
    if (api != null && api.isConfigured) {
      try {
        final full = await api.getPlaylist(base.id);
        return full.copyWith(
          name: full.name.isNotEmpty ? full.name : base.name,
          images: full.images.isNotEmpty ? full.images : base.images,
        );
      } catch (_) {}
    }
    return null;
  }

  Future<List<SpotifyPlaylist>> _fetchSpClientPlaylists(
    String user,
    Map<String, String> headers,
  ) async {
    try {
      final res = await _client.get(
        Uri.parse(
          '$_spclient/playlist/v2/user/${Uri.encodeComponent(user)}/rootlist'
          '?decorate=revision,attributes,length,owner&from=0&length=$_playlistLimit',
        ),
        headers: headers,
      );
      if (res.statusCode != 200) return const [];
      final json =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final rawPlaylists = RootlistParser.parse(json);
      final result = <SpotifyPlaylist>[];
      for (final p in rawPlaylists) {
        if (p.id.isEmpty) continue;
        // Every playlist keeps at least its ID; the tracks of the rest are
        // read over the following backups
        final full = result.length < _maxPlaylistsWithTracks
            ? await _fetchSingleSpClientPlaylist(p, headers)
            : null;
        result.add(full ?? p);
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  Future<List<SpotifyTrack>> _fetchPathfinderLikedTracks(
    Map<String, String> headers,
  ) async {
    try {
      final pathfinder = PathfinderClient(
        _client,
        headers: () async => headers,
      );
      final all = <SpotifyTrack>[];
      var offset = 0;
      const pageSize = 50;
      for (var page = 0; page < 300; page++) {
        final data = await pathfinder.query(
          PathfinderOperation.fetchLibraryTracks,
          {'offset': offset, 'limit': pageSize},
        );
        final parsed = PathfinderParsers.libraryTracksPage(data);
        if (parsed.items.isEmpty) break;
        all.addAll(parsed.items);
        offset += parsed.items.length;
        if (parsed.totalCount > 0) {
          if (offset >= parsed.totalCount) break;
        } else if (parsed.items.length < pageSize) {
          break;
        }
      }
      return all;
    } catch (_) {
      return const [];
    }
  }

  Future<List<SpotifyTrack>> _fetchWebApiLikedTracks(
    Map<String, String> headers,
  ) async {
    try {
      final likedItems = await _pages(
        '$_baseUrl/me/tracks?limit=50',
        headers,
        (json) => json['items'],
      );
      return [
        for (final item in likedItems)
          if (item is Map<String, dynamic> &&
              item['track'] is Map<String, dynamic>)
            SpotifyTrack.fromJson(
              item['track'] as Map<String, dynamic>,
            ).copyWith(addedAt: SpotifyTrack.parseAddedAt(item['added_at'])),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<List<SpotifyPlaylist>> _fetchWebApiPlaylists(
    Map<String, String> headers,
  ) async {
    try {
      final rawPlaylists = await _pages(
        '$_baseUrl/me/playlists?limit=50',
        headers,
        (json) => json['items'],
      );
      final playlists = <SpotifyPlaylist>[];
      for (final item in rawPlaylists) {
        if (item is! Map<String, dynamic>) continue;
        var playlist = SpotifyPlaylist.fromJson(item);
        if (playlist.id.isEmpty) continue;
        if (playlist.tracks.isEmpty &&
            playlists.length < _maxPlaylistsWithTracks) {
          final full = await _fetchSingleSpClientPlaylist(playlist, headers);
          if (full != null) playlist = full;
        }
        playlists.add(playlist);
      }
      return playlists;
    } catch (_) {
      return const [];
    }
  }

  Future<List<Object?>> _pages(
    String firstUrl,
    Map<String, String> headers,
    Object? Function(Map<String, dynamic> json) itemsOf, {
    int maxPages = 6,
  }) async {
    final result = <Object?>[];
    String? url = firstUrl;
    for (var page = 0; url != null && page < maxPages; page++) {
      final json = await _getJson(url, headers);
      final items = itemsOf(json);
      if (items is List) result.addAll(items);
      url = json['next'] as String?;
    }
    return result;
  }

  Future<Map<String, dynamic>> _getJson(
    String url,
    Map<String, String> headers,
  ) async {
    final res = await _client
        .get(Uri.parse(url), headers: headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw HttpException(
        'Backup request failed (HTTP ${res.statusCode})',
        uri: Uri.parse(url),
      );
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unexpected backup response format');
    }
    return decoded;
  }
}

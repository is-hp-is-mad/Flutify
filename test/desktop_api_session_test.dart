import 'dart:convert';

import 'package:flutify_app/models/playlist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/services/auth/client_profile.dart';
import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/auth/spotify_auth_service.dart';
import 'package:flutify_app/services/library/library_source.dart';
import 'package:flutify_app/services/playplay/playplay_native_ffi.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage/auth_session_store.dart';
import 'package:flutify_app/services/storage/key_value_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'watchfeed/support/dart_watch_feed_parser.dart';
import 'watchfeed/watch_feed_fixtures.dart';

void main() {
  const track = SpotifyTrack(id: 't', name: 'Track');
  const playlist = SpotifyPlaylist(id: 'abcdefghijklmnopqrstuv', name: 'List');
  late AuthSessionStore storage;
  late bool enabled;
  late List<http.Request> requests;
  late SpotifyApiService api;

  setUp(() async {
    final expiry = DateTime.now()
        .add(const Duration(hours: 1))
        .millisecondsSinceEpoch;
    storage = AuthSessionStore(MemoryKeyValueStore());
    await storage.markDesktopSession();
    await storage.setSpDc('session');
    await storage.setUsername('me');
    await storage.setAccessToken('web');
    await storage.setClientToken('web-client');
    await storage.setAccessTokenExpiry(expiry);
    await storage.setPlayPlayCredentials(
      owner: 'me',
      refreshToken: 'refresh',
      dpopPem: 'key',
      accessToken: 'desktop',
      accessExpiryMs: expiry,
    );
    await storage.setPlayPlayClientToken('desktop-client', expiry);
    enabled = false;
    requests = [];
    final client = MockClient((r) async {
      requests.add(r);
      final feed = switch (r.url.path) {
        '/browsita/v1/browse' => browseResponse(),
        '/watch-feed-entrypoints/v1/discovery-from-seed' => seedResponse(),
        '/watch-feed-view/v1/feed' => feedResponse(items: [previewItem('t')]),
        _ => null,
      };
      if (feed != null) return http.Response.bytes(feed, 200);
      if (r.url.path.endsWith('/rootlist')) {
        final first = r.url.queryParameters['from'] == '0';
        return http.Response(
          jsonEncode({
            'length': 3,
            'contents': {
              'items': [
                if (first) {'uri': 'spotify:start-group:folder'},
                {'uri': 'spotify:playlist:${first ? 'a' : 'b'}'},
              ],
              'metaItems': [
                if (first) {},
                {
                  'attributes': {'name': 'List', 'picture': 'YQ=='},
                },
              ],
            },
          }),
          200,
        );
      }
      if (r.url.path.endsWith('/changes')) return http.Response('{}', 200);
      if (r.url.path.endsWith('/playlist')) {
        return http.Response(
          '{"uri":"spotify:playlist:abcdefghijklmnopqrstuv"}',
          200,
        );
      }
      if (r.method == 'GET') {
        return http.Response(
          '{"attributes":{"name":"List"},"length":0,"contents":{"items":[]}}',
          200,
        );
      }
      final body = jsonDecode(r.body) as Map;
      if (body['operationName'] == 'home') {
        return http.Response(
          '{"data":{"home":{"greeting":{"translatedBaseText":"OK"}}}}',
          200,
        );
      }
      if (body['operationName'] == 'searchDesktop') {
        return http.Response(
          '{"data":{"searchV2":{"tracksV2":{"totalCount":0,"items":[]},'
          '"artists":{"totalCount":0,"items":[]},'
          '"playlists":{"totalCount":0,"items":[]}}}}',
          200,
        );
      }
      if (body['operationName'] == 'editablePlaylists') {
        final offset = body['variables']['offset'];
        return http.Response(
          jsonEncode({
            'data': {
              'me': {
                'editablePlaylists': {
                  'totalCount': 2,
                  'items': [
                    {
                      'item': {
                        '__typename': 'PlaylistResponseWrapper',
                        'data': {
                          'uri': 'spotify:playlist:p$offset',
                          'name': 'List',
                        },
                      },
                    },
                  ],
                },
              },
            },
          }),
          200,
        );
      }
      return http.Response('{"data":{}}', 200);
    });
    api = SpotifyApiService(storage, client, const DartWatchFeedDecoder())
      ..attachAuth(SpotifyAuthService(storage, client))
      ..attachDesktopAuth(
        PlayPlayDesktopAuthService(
          storage,
          isEnabled: () => enabled,
          client: client,
        ),
      );
  });

  void checkHeaders(SpotifyClientProfile profile) {
    expect(requests, isNotEmpty);
    for (final r in requests) {
      expect(r.headers['authorization'], 'Bearer ${profile.name}');
      expect(r.headers['client-token'], '${profile.name}-client');
      expect(r.headers['user-agent'], profile.userAgent);
      for (final entry in profile.headers.entries) {
        expect(r.headers[entry.key], entry.value);
      }
      if (profile == SpotifyClientProfile.desktop) {
        expect(r.headers.containsKey('origin'), isFalse);
        expect(r.headers.containsKey('referer'), isFalse);
      }
    }
    requests.clear();
  }

  Future<PlayPlayDesktopAuthService> expireGrant({
    void Function()? onSign,
    int code = -3,
  }) async {
    enabled = true;
    await storage.setPlayPlayCredentials(
      owner: 'me',
      refreshToken: 'refresh',
      dpopPem: 'key',
      accessToken: '',
      accessExpiryMs: 0,
    );
    final auth = PlayPlayDesktopAuthService(
      storage,
      isEnabled: () => enabled,
      client: MockClient((_) async => fail('unexpected token request')),
      sign: (_, _, _, {nonce}) {
        onSign?.call();
        throw DpopSigningException(code);
      },
    );
    api.attachDesktopAuth(auth);
    return auth;
  }

  test('首页、搜索、音乐库首次请求就能切回 Web，不重发请求', () async {
    for (final read in <Future<void> Function()>[
      () async => expect((await api.getHome()).greeting, 'OK'),
      () async => expect((await api.searchPage('music')).tracks.items, isEmpty),
      () async => expect(await api.library.fetchPlaylists(), hasLength(2)),
    ]) {
      final auth = await expireGrant();
      await read();
      expect(auth.fellBackToWeb, isTrue);
      expect(
        requests.map((r) => '${r.url}:${r.body}').toSet(),
        hasLength(requests.length),
      );
      checkHeaders(SpotifyClientProfile.web);
    }
  });

  test('并发读取共享失效处理，写入不改用 Web 重放', () async {
    var signs = 0;
    await expireGrant(onSign: () => signs++);
    await Future.wait<Object>([
      api.getHome(),
      api.getCategories(),
      api.sessionHeaders(),
    ]);
    expect(signs, 1);
    expect(requests, hasLength(2));
    checkHeaders(SpotifyClientProfile.web);
    await expireGrant();
    await expectLater(
      api.library.addTrackToPlaylist('spotify:playlist:p', track),
      throwsA(isA<LibrarySourceException>()),
    );
    expect(requests, isEmpty);
  });

  test('临时签名故障或者账号已变化时不回退', () async {
    await expireGrant(code: -5);
    await expectLater(api.getHome(), throwsA(isA<SpotifyDataException>()));
    expect(storage.playPlayRefreshToken, 'refresh');
    await expireGrant(
      onSign: () {
        storage.setUsername('other');
      },
    );
    await expectLater(api.getHome(), throwsA(isA<SpotifyDataException>()));
    expect(storage.playPlayRefreshToken, 'refresh');
    expect(requests, isEmpty);
  });

  test('同一个 LibraryProvider 数据源在开关切换和换号后按当前会话发请求', () async {
    final library = api.library;
    await library.addTrackToPlaylist('spotify:playlist:p', track);
    checkHeaders(SpotifyClientProfile.web);
    enabled = true;
    await api.getPlaylist(playlist.id);
    await api.watchPlaylist(playlist.id).toList();
    await library.addTrackToPlaylist('spotify:playlist:p', track);
    await library.setPlaylistSaved(playlist, true);
    await library.createPlaylist('List', [track]);
    final changes = requests.where((r) => r.url.path.endsWith('/changes'));
    expect(changes, hasLength(2));
    for (final request in changes) {
      expect(
        jsonDecode(request.body)['deltas'][0]['info']['source']['client'],
        'CLIENT',
      );
    }
    checkHeaders(SpotifyClientProfile.desktop);
    enabled = false;
    await library.setPlaylistSaved(playlist, false);
    expect(requests.single.body, contains('WEBPLAYER'));
    checkHeaders(SpotifyClientProfile.web);
    enabled = true;
    await storage.setUsername('other');
    await library.addTrackToPlaylist('spotify:playlist:p', track);
    checkHeaders(SpotifyClientProfile.web);
  });

  test('歌单翻页按原始条目偏移，短页仍继续获取可编辑歌单', () async {
    enabled = true;
    final saved = await api.library.fetchPlaylists();
    expect(saved.map((e) => e.id), ['a', 'b']);
    expect(requests.map((r) => r.url.queryParameters['from']), ['0', '2']);
    checkHeaders(SpotifyClientProfile.desktop);
    final editable = await api.library.fetchEditablePlaylists(track);
    expect(editable.map((e) => e.uri), [
      'spotify:playlist:p0',
      'spotify:playlist:p1',
    ]);
    checkHeaders(SpotifyClientProfile.desktop);
  });

  test('发现流按当前会话换令牌，protobuf 接口始终声明 Android', () async {
    Future<void> check(SpotifyClientProfile profile) async {
      final feed = api.watchFeed;
      expect((await feed.fetchBrowseShelf())?.entries, isNotEmpty);
      final seed = await feed.fetchSeedShelf(
        trackUri: 'spotify:track:t',
        creatorUri: 'spotify:artist:a',
      );
      expect(seed?.entries, isNotEmpty);
      // The empty watchFeedView result falls back to the protobuf feed
      final page = await feed.fetchFeed('spotify:watch-feed:discovery-feed:x');
      expect(page.items, hasLength(1));
      await feed.fetchEntityFeed('spotify:watch-feed:artist:a');

      final proto = [
        for (final r in requests)
          if (r.url.host == 'spclient.wg.spotify.com') r,
      ];
      expect(proto, hasLength(3));
      for (final r in proto) {
        expect(r.headers['authorization'], 'Bearer ${profile.name}');
        expect(r.headers['client-token'], '${profile.name}-client');
        expect(r.headers['app-platform'], 'Android');
        expect(r.headers['user-agent'], contains('Android'));
        expect(r.headers.containsKey('origin'), isFalse);
      }
      requests.removeWhere(proto.contains);
      expect(
        requests.map((r) => (jsonDecode(r.body) as Map)['operationName']),
        ['watchFeedView', 'watchFeedEntity'],
      );
      checkHeaders(profile);
    }

    await check(SpotifyClientProfile.web);
    enabled = true;
    await check(SpotifyClientProfile.desktop);
    enabled = false;
    await check(SpotifyClientProfile.web);
    // Authorized for another account: stays on Web
    enabled = true;
    await storage.setUsername('other');
    await check(SpotifyClientProfile.web);
  });
}

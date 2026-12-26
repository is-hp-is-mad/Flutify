import 'dart:async';
import 'dart:io';

import 'package:flutify_app/services/backup/public_playlist_checker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const id = '0123456789abcdefABCDEF';

  String page(String props) =>
      '<html><body><script id="__NEXT_DATA__" type="application/json">'
      '{"props":{"pageProps":$props}}</script></body></html>';
  final found = page(
    '{"state":{"data":{"entity":{"type":"playlist",'
    '"uri":"spotify:playlist:$id","trackList":[]}}}}',
  );
  final missing = page('{"status":404,"title":"Page not found"}');

  Future<bool?> check(FutureOr<http.Response> Function() answer) =>
      PublicPlaylistChecker(
        client: MockClient((_) async => answer()),
      ).isPublic(id);

  test('请求里没有 cookie 和令牌', () async {
    late http.Request sent;
    final checker = PublicPlaylistChecker(
      client: MockClient((request) async {
        sent = request;
        return http.Response(found, 200);
      }),
    );
    expect(await checker.isPublic(id), isTrue);
    expect(sent.url.toString(), 'https://open.spotify.com/embed/playlist/$id');
    final names = sent.headers.keys.map((k) => k.toLowerCase());
    expect(names, isNot(contains('cookie')));
    expect(names, isNot(contains('authorization')));
    expect(names, isNot(contains('client-token')));
  });

  test('能打开的是公开，空歌单也算；页面说没有的是非公开', () async {
    expect(await check(() => http.Response(found, 200)), isTrue);
    expect(await check(() => http.Response(missing, 200)), isFalse);
    expect(await check(() => http.Response(missing, 404)), isFalse);
  });

  test('断网、限流、服务器出错、看不懂的页面都不下结论', () async {
    expect(await check(() => throw const SocketException('offline')), isNull);
    expect(await check(() => throw TimeoutException('slow')), isNull);
    expect(await check(() => http.Response('Too many requests', 429)), isNull);
    expect(await check(() => http.Response('', 404)), isNull);
    expect(
      await check(() => http.Response(page('{"status":500}'), 500)),
      isNull,
    );
    expect(await check(() => http.Response('<html></html>', 200)), isNull);
    expect(await check(() => http.Response(page('{broken'), 200)), isNull);
    // Another playlist's page is no answer for this one
    expect(
      await check(
        () =>
            http.Response(found.replaceAll(id, 'zzzzzzzzzzzzzzzzzzzzzz'), 200),
      ),
      isNull,
    );
  });

  test('本机自己编的 ID 不发请求', () async {
    final checker = PublicPlaylistChecker(
      client: MockClient((_) async => fail('no request expected')),
    );
    for (final local in ['local_1', 'imported_1', 'backup_liked_a@b.c', '']) {
      expect(await checker.isPublic(local), isNull);
    }
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/services/eme/chrome/linux_firefox.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'LinuxFirefox.writeProfilePrefs enables Widevine EME and autoplay',
    () async {
      final dir = await Directory.systemTemp.createTemp('flutify_ff_prefs_');
      addTearDown(() => dir.delete(recursive: true));
      await LinuxFirefox.writeProfilePrefs(dir);
      final text = await File(
        '${dir.path}${Platform.pathSeparator}user.js',
      ).readAsString();
      expect(text, contains('media.eme.enabled", true'));
      expect(text, contains('media.gmp-widevinecdm.enabled", true'));
      expect(text, contains('media.autoplay.default", 0'));
    },
  );

  test('LinuxFirefox.looksLikeFirefox identifies Firefox-based browsers', () {
    expect(LinuxFirefox.looksLikeFirefox('/usr/bin/firefox'), isTrue);
    expect(LinuxFirefox.looksLikeFirefox('firefox-esr'), isTrue);
    expect(LinuxFirefox.looksLikeFirefox('librewolf'), isTrue);
    expect(LinuxFirefox.looksLikeFirefox('google-chrome'), isFalse);
  });

  test(
    'FirefoxPage speaks W3C WebDriver BiDi for navigation, JS, cookies, and events',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final receivedMethods = <String>[];
      server.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.listen((raw) {
          final msg = jsonDecode(raw as String) as Map<String, dynamic>;
          final id = msg['id'] as int;
          final method = msg['method'] as String;
          receivedMethods.add(method);

          Map<String, dynamic> result = {};
          if (method == 'browsingContext.getTree') {
            result = {
              'contexts': [
                {'context': 'ctx-1'},
              ],
            };
          } else if (method == 'script.evaluate') {
            result = {
              'result': {'type': 'string', 'value': '42'},
            };
          } else if (method == 'storage.getCookies') {
            result = {
              'cookies': [
                {
                  'name': 'sp_dc',
                  'domain': '.spotify.com',
                  'value': {'type': 'string', 'value': 'secret-sp-dc'},
                },
                {
                  'name': 'other',
                  'domain': 'example.com',
                  'value': {'type': 'string', 'value': 'ignored'},
                },
              ],
            };
          }

          ws.add(jsonEncode({'id': id, 'type': 'success', 'result': result}));

          if (method == 'browsingContext.navigate') {
            ws.add(
              jsonEncode({
                'type': 'event',
                'method': 'script.message',
                'params': {
                  'channel': '__emeEvent',
                  'data': {'type': 'string', 'value': '{"type":"ready"}'},
                },
              }),
            );
          }
        });
      });

      final bidi = await BidiSession.connect(
        Uri.parse('ws://127.0.0.1:${server.port}/session'),
      );
      final page = FirefoxPage(bidi);
      addTearDown(() async {
        await page.dispose();
        await bidi.close();
      });

      await page.initialize();
      final eventFuture = page.emeEvents.first;
      await page.navigate('https://open.spotify.com/');
      expect(await eventFuture, '{"type":"ready"}');
      expect(await page.callAsync('return "42"'), '42');
      final cookies = await page.cookies('https://open.spotify.com/');
      expect(cookies, {'sp_dc': 'secret-sp-dc'});
      await page.clearBrowserCookies();

      expect(
        receivedMethods,
        containsAll([
          'session.new',
          'session.subscribe',
          'browsingContext.getTree',
          'script.addPreloadScript',
          'browsingContext.navigate',
          'script.evaluate',
          'storage.getCookies',
          'storage.deleteCookies',
        ]),
      );
    },
  );
}

import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/services/tv_sign_in/tv_sign_in_cipher.dart';
import 'package:flutify_app/services/tv_sign_in/tv_sign_in_host.dart';
import 'package:flutify_app/services/tv_sign_in/tv_sign_in_link.dart';
import 'package:flutify_app/services/tv_sign_in/tv_sign_in_sender.dart';
import 'package:flutter_test/flutter_test.dart';

const _text = TvSignInPageText(
  language: 'en',
  title: 'Sign in <b>',
  body: 'body',
  open: 'Open',
  hint: 'hint',
  otherBrowser: 'other',
);

void main() {
  group('cipher', () {
    test('opens what it sealed, which looks different each time', () {
      final cipher = TvSignInCipher.random();
      final plain = utf8.encode('x' * 100);
      final a = cipher.seal(plain);
      expect(cipher.open(a), plain);
      expect(cipher.seal(plain), isNot(a));
      expect(latin1.decode(a), isNot(contains('xxxx')));
    });

    test('refuses changed data and another key', () {
      final cipher = TvSignInCipher.random();
      final sealed = cipher.seal(utf8.encode('secret'));
      for (final i in [0, 20, sealed.length - 1]) {
        final changed = [...sealed]..[i] ^= 1;
        expect(cipher.open(changed), isNull);
      }
      expect(TvSignInCipher.random().open(sealed), isNull);
      expect(cipher.open(const []), isNull);
    });

    test('survives being written down', () {
      final cipher = TvSignInCipher.random();
      final read = TvSignInCipher.parse(cipher.encoded)!;
      expect(read.key, cipher.key);
      expect(read.code, cipher.code);
      expect(cipher.code, matches(r'^\d{4}$'));
      expect(TvSignInCipher.parse('abc'), isNull);
      expect(TvSignInCipher.parse('***'), isNull);
    });
  });

  group('link', () {
    final key = TvSignInCipher.random().encoded;

    test('fits the QR code', () {
      final link = TvSignInLink(
        host: InternetAddress('192.168.100.200'),
        port: 65535,
        cipher: TvSignInCipher.parse(key)!,
      );
      expect(link.page.length, lessThan(70));
      expect(TvSignInLink.parse(link.uri)!.page, link.page);
    });

    test('only leads to devices at home', () {
      for (final host in ['192.168.1.5', '10.0.0.2', '172.20.1.1']) {
        expect(
          TvSignInLink.parse('flutify-tv://$host:4000/$key'),
          isNotNull,
          reason: host,
        );
      }
      for (final raw in [
        'flutify-tv://8.8.8.8:4000/$key',
        'flutify-tv://172.32.0.1:4000/$key',
        'flutify-tv://example.com:4000/$key',
        'flutify-tv://192.168.1.5/$key',
        'flutify-tv://192.168.1.5:4000/',
        'flutify:toggle',
        'http://192.168.1.5:4000/$key',
      ]) {
        expect(TvSignInLink.parse(raw), isNull, reason: raw);
      }
    });
  });

  group('from the phone to the TV', () {
    late TvSignInHost host;

    setUp(() async {
      host = (await TvSignInHost.start(
        _text,
        address: InternetAddress.loopbackIPv4,
      ))!;
    });
    tearDown(() => host.close());

    Future<(int, String)> get(String path) async {
      final socket = await Socket.connect(host.link.host, host.link.port);
      socket.write(
        'GET $path HTTP/1.1\r\nHost: tv\r\nConnection: close\r\n\r\n',
      );
      final reply = await utf8.decodeStream(socket);
      return (int.parse(reply.split(' ')[1]), reply);
    }

    test('arrives once', () async {
      await sendTvSignIn(host.link, 'AQ-cookie');
      expect(await host.spDc, 'AQ-cookie');
      expect(
        sendTvSignIn(host.link, 'another'),
        throwsA(isA<TvSignInRefused>()),
      );
    });

    test('needs the key from the QR code', () async {
      final wrong = TvSignInLink(
        host: host.link.host,
        port: host.link.port,
        cipher: TvSignInCipher.random(),
      );
      await expectLater(
        sendTvSignIn(wrong, 'AQ-cookie'),
        throwsA(isA<TvSignInRefused>()),
      );
    });

    test('the page never holds the key', () async {
      final (status, page) = await get('/');
      expect(status, 200);
      expect(page, contains('flutify-tv://'));
      expect(page, contains('Sign in &lt;b&gt;'));
      expect(page, isNot(contains(host.link.cipher.encoded)));
      expect((await get('/else')).$1, 404);
    });
  });
}

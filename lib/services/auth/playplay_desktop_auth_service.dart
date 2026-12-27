import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../playplay/playplay_native_ffi.dart';
import '../storage/auth_session_store.dart';

/// Zero-click Spotify Desktop OAuth2 PKCE + RFC 9449 DPoP ES256 authentication
/// service for PlayPlay v5 playback.
///
/// Nothing is requested or imported while the Desktop API setting is off (see
/// [isEnabled]); credentials stored earlier are left alone.
///
/// How zero-click authorization works:
/// 1. Immediately after Flutify's WebView finishes `open.spotify.com` sign-in,
///    the WebView already holds valid Spotify session cookies.
/// 2. [authorizeViaWebView] opens a loopback listener on `127.0.0.1:<port>/login`
///    and navigates that same WebView to `accounts.spotify.com/oauth2/v2/auth`
///    with Desktop `client_id = 65b708073fc0480ea92a077233ca87bd` + PKCE S256.
/// 3. Spotify auto-redirects straight to `http://127.0.0.1:<port>/login?code=...`
///    (and Flutify's existing `kConsentAutoApproveScript` auto-clicks any
///    consent button if ever shown), requiring **zero user clicks**.
/// 4. The code is exchanged with a freshly generated P-256 ES256 DPoP keypair
///    at `POST https://accounts.spotify.com/api/token` (with automatic
///    `dpop-nonce` retry), and persisted in [AuthSessionStore].
class PlayPlayDesktopAuthService {
  static const String desktopClientId = '65b708073fc0480ea92a077233ca87bd';
  static const String desktopUserAgent =
      'Spotify/130100234 Win32_x86_64/0 (PC laptop)';
  static const int _refreshMarginMs = 60 * 1000;

  final AuthSessionStore _storage;
  final http.Client _client;

  /// Whether the user has turned on Desktop API playback. Asked each time
  /// before obtaining credentials, so a change in settings counts right away.
  final bool Function() isEnabled;

  final File? Function() _localDbrtsFile;

  Future<String>? _accessInFlight;
  Future<String>? _clientTokenInFlight;

  PlayPlayDesktopAuthService(
    this._storage, {
    required this.isEnabled,
    http.Client? client,
    @visibleForTesting File? Function()? localDbrtsFile,
  }) : _client = client ?? http.Client(),
       _localDbrtsFile = localDbrtsFile ?? _defaultDbrtsFile;

  bool get hasDesktopCredentials =>
      _storage.playPlayRefreshToken.isNotEmpty &&
      _storage.playPlayDpopPem.isNotEmpty;

  static bool _isFresh(int expiryMs) =>
      expiryMs > DateTime.now().millisecondsSinceEpoch + _refreshMarginMs;

  static String _randomBase64Url(int byteLen) {
    final rng = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(byteLen, (_) => rng.nextInt(256)),
    );
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Zero-click OAuth2 PKCE + DPoP authorization inside the already-signed-in
  /// WebView. Returns `true` if Desktop PlayPlay credentials are available.
  /// Does nothing while the Desktop API setting is off.
  Future<bool> authorizeViaWebView(
    Future<void> Function(String url) navigateWebView, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    if (hasDesktopCredentials) return true;
    if (!isEnabled()) return false;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/login';
    final codeVerifier = _randomBase64Url(48);
    final codeChallenge = base64UrlEncode(
      sha256.convert(utf8.encode(codeVerifier)).bytes,
    ).replaceAll('=', '');
    final state = _randomBase64Url(16);

    final codeCompleter = Completer<String>();
    final sub = server.listen((HttpRequest req) async {
      try {
        final q = req.uri.queryParameters;
        final code = q['code'];
        final err = q['error'];
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write(
            '<!doctype html><html><body style="background:#0f1115;color:#e6edf3;font-family:sans-serif;display:grid;place-items:center;height:100vh">'
            '<div>Authorization complete. Returning to Flutify...</div></body></html>',
          );
        await req.response.close();
        if (code != null && code.isNotEmpty && !codeCompleter.isCompleted) {
          codeCompleter.complete(code);
        } else if (err != null && !codeCompleter.isCompleted) {
          codeCompleter.completeError(StateError('OAuth error: $err'));
        }
      } catch (e) {
        if (!codeCompleter.isCompleted) codeCompleter.completeError(e);
      }
    });

    try {
      final authUri = Uri.https('accounts.spotify.com', '/oauth2/v2/auth', {
        'client_id': desktopClientId,
        'response_type': 'code',
        'redirect_uri': redirectUri,
        'code_challenge': codeChallenge,
        'code_challenge_method': 'S256',
        'state': state,
        'scope':
            'streaming user-read-email user-read-private user-read-playback-state user-modify-playback-state',
      });
      debugPrint('[playplay-auth] Starting zero-click Desktop OAuth2 PKCE');
      await navigateWebView(authUri.toString());

      final code = await codeCompleter.future.timeout(timeout);
      final dpopPem = PlayPlayNativeFfi.generateEs256Pem();
      await _exchangeCodeWithDpop(
        code: code,
        codeVerifier: codeVerifier,
        redirectUri: redirectUri,
        dpopPem: dpopPem,
      );
      debugPrint(
        '[playplay-auth] Zero-click Desktop DPoP authorization succeeded',
      );
      return true;
    } catch (e) {
      debugPrint(
        '[playplay-auth] Silent OAuth2 PKCE failed ($e), trying local dbrts fallback',
      );
      return await tryImportLocalDbrts();
    } finally {
      await sub.cancel();
      await server.close(force: true);
    }
  }

  Future<void> _exchangeCodeWithDpop({
    required String code,
    required String codeVerifier,
    required String redirectUri,
    required String dpopPem,
  }) async {
    const tokenUrl = 'https://accounts.spotify.com/api/token';
    String? nonce;
    for (var attempt = 0; attempt < 2; attempt++) {
      final dpop = PlayPlayNativeFfi.makeDpopJwt(
        dpopPem,
        'POST',
        tokenUrl,
        nonce: nonce,
      );
      final resp = await _client.post(
        Uri.parse(tokenUrl),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'DPoP': dpop,
          'User-Agent': desktopUserAgent,
        },
        body: {
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': redirectUri,
          'client_id': desktopClientId,
          'code_verifier': codeVerifier,
        },
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final access = data['access_token'] as String? ?? '';
        final refresh = data['refresh_token'] as String? ?? '';
        final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
        if (access.isEmpty || refresh.isEmpty) {
          throw StateError('OAuth token response missing access/refresh token');
        }
        final expiryMs =
            DateTime.now().millisecondsSinceEpoch + expiresIn * 1000;
        await _storage.setPlayPlayCredentials(
          refreshToken: refresh,
          dpopPem: dpopPem,
          accessToken: access,
          accessExpiryMs: expiryMs,
        );
        return;
      }
      final nextNonce =
          resp.headers['dpop-nonce'] ?? resp.headers['DPoP-Nonce'];
      if (nextNonce != null && nextNonce.isNotEmpty && attempt == 0) {
        nonce = nextNonce;
        continue;
      }
      throw StateError(
        'Desktop OAuth2 code exchange failed HTTP ${resp.statusCode}: ${resp.body}',
      );
    }
  }

  /// Optional zero-network fallback on desktop: imports local Spotify Desktop
  /// `dbrts` (DpopBoundRefreshTokenStorage) if present. The file isn't read
  /// while the Desktop API setting is off.
  Future<bool> tryImportLocalDbrts() async {
    if (hasDesktopCredentials) return true;
    if (!isEnabled()) return false;
    final File? f = _localDbrtsFile();
    if (f == null || !f.existsSync()) return false;
    try {
      final raw = await f.readAsBytes();
      final top = _pbFields(raw);
      final itemBytes = top.firstWhere((e) => e.$1 == 1).$2;
      final item = _pbFields(itemBytes);
      final rtMsg = _pbFields(item.firstWhere((e) => e.$1 == 1).$2);
      final dpopMsg = _pbFields(item.firstWhere((e) => e.$1 == 2).$2);
      final refreshToken = utf8.decode(rtMsg.firstWhere((e) => e.$1 == 1).$2);
      final pem = utf8.decode(
        _pbFields(
          dpopMsg.firstWhere((e) => e.$1 == 1).$2,
        ).firstWhere((e) => e.$1 == 1).$2,
      );
      if (refreshToken.isNotEmpty && pem.contains('PRIVATE KEY')) {
        await _storage.setPlayPlayCredentials(
          refreshToken: refreshToken,
          dpopPem: pem,
          accessToken: '',
          accessExpiryMs: 0,
        );
        debugPrint('[playplay-auth] Auto-imported local Spotify Desktop dbrts');
        return true;
      }
    } catch (e) {
      debugPrint('[playplay-auth] Local dbrts import skipped: $e');
    }
    return false;
  }

  static File? _defaultDbrtsFile() {
    if (kIsWeb) return null;
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'] ?? '';
      return local.isEmpty ? null : File('$local\\Spotify\\dbrts');
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? '';
      return home.isEmpty
          ? null
          : File('$home/Library/Application Support/Spotify/dbrts');
    }
    if (Platform.isLinux) {
      final home = Platform.environment['HOME'] ?? '';
      final xdg = Platform.environment['XDG_CACHE_HOME'] ?? '$home/.cache';
      return File('$xdg/spotify/dbrts');
    }
    return null;
  }

  /// Returns a valid Desktop DPoP-refreshed Bearer Access Token.
  Future<String> ensureDesktopAccessToken() async {
    if (!hasDesktopCredentials) {
      await tryImportLocalDbrts();
    }
    if (!hasDesktopCredentials) {
      throw StateError('Desktop PlayPlay credentials not available');
    }
    if (_storage.playPlayAccessToken.isNotEmpty &&
        _isFresh(_storage.playPlayAccessExpiry)) {
      return _storage.playPlayAccessToken;
    }
    if (_accessInFlight != null) return _accessInFlight!;
    late final Future<String> pending;
    pending = _refreshDesktopAccessToken().whenComplete(() {
      if (identical(_accessInFlight, pending)) _accessInFlight = null;
    });
    return _accessInFlight = pending;
  }

  Future<String> _refreshDesktopAccessToken() async {
    const tokenUrl = 'https://accounts.spotify.com/api/token';
    final pem = _storage.playPlayDpopPem;
    final refreshToken = _storage.playPlayRefreshToken;
    String? nonce;

    for (var attempt = 0; attempt < 2; attempt++) {
      final dpop = PlayPlayNativeFfi.makeDpopJwt(
        pem,
        'POST',
        tokenUrl,
        nonce: nonce,
      );
      final resp = await _client.post(
        Uri.parse(tokenUrl),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'DPoP': dpop,
          'User-Agent': desktopUserAgent,
        },
        body: {
          'grant_type': 'refresh_token',
          'refresh_token': refreshToken,
          'client_id': desktopClientId,
        },
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final access = data['access_token'] as String? ?? '';
        final newRefresh = (data['refresh_token'] as String?) ?? refreshToken;
        final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
        final expiryMs =
            DateTime.now().millisecondsSinceEpoch + expiresIn * 1000;
        await _storage.setPlayPlayCredentials(
          refreshToken: newRefresh,
          dpopPem: pem,
          accessToken: access,
          accessExpiryMs: expiryMs,
        );
        return access;
      }
      final nextNonce =
          resp.headers['dpop-nonce'] ?? resp.headers['DPoP-Nonce'];
      if (nextNonce != null && nextNonce.isNotEmpty && attempt == 0) {
        nonce = nextNonce;
        continue;
      }
      throw StateError(
        'Desktop DPoP refresh failed HTTP ${resp.statusCode}: ${resp.body}',
      );
    }
    throw StateError('Desktop DPoP refresh exhausted retries');
  }

  /// Returns a valid Desktop `client-token` matching `desktopClientId`.
  Future<String> ensureDesktopClientToken() async {
    if (_storage.playPlayClientToken.isNotEmpty &&
        _isFresh(_storage.playPlayClientTokenExpiry)) {
      return _storage.playPlayClientToken;
    }
    if (_clientTokenInFlight != null) return _clientTokenInFlight!;
    late final Future<String> pending;
    pending = _fetchDesktopClientToken().whenComplete(() {
      if (identical(_clientTokenInFlight, pending)) _clientTokenInFlight = null;
    });
    return _clientTokenInFlight = pending;
  }

  Future<String> _fetchDesktopClientToken() async {
    final winData = _concat([
      _pbVarint(1, 10),
      _pbVarint(3, 22631),
      _pbVarint(5, 9),
    ]);
    final sdkData = _concat([
      _pbBytes(1, _pbBytes(4, winData)),
      _pbBytes(2, utf8.encode(_randomBase64Url(16))),
    ]);
    final clientData = _concat([
      _pbBytes(1, utf8.encode('1.3.1.234')),
      _pbBytes(2, utf8.encode(desktopClientId)),
      _pbBytes(3, sdkData),
    ]);
    final pbReq = _concat([_pbVarint(1, 1), _pbBytes(2, clientData)]);

    final resp = await _client.post(
      Uri.parse('https://clienttoken.spotify.com/v1/clienttoken'),
      headers: {
        'Content-Type': 'application/x-protobuf',
        'Accept': 'application/json',
        'User-Agent': desktopUserAgent,
      },
      body: pbReq,
    );
    if (resp.statusCode != 200) {
      throw StateError('Desktop client-token HTTP ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final granted = data['granted_token'] as Map<String, dynamic>?;
    final token = granted?['token'] as String? ?? '';
    final ttl = (granted?['expires_after_seconds'] as num?)?.toInt() ?? 3600;
    if (token.isEmpty) {
      throw StateError('Desktop client-token response missing token');
    }
    final expiryMs = DateTime.now().millisecondsSinceEpoch + ttl * 1000;
    await _storage.setPlayPlayClientToken(token, expiryMs);
    return token;
  }

  // Minimal Protobuf helpers for dbrts & client-token
  static Uint8List _encodeVarint(int value) {
    final out = <int>[];
    var v = value;
    while (true) {
      final b = v & 0x7F;
      v >>>= 7;
      if (v != 0) {
        out.add(b | 0x80);
      } else {
        out.add(b);
        break;
      }
    }
    return Uint8List.fromList(out);
  }

  static Uint8List _pbVarint(int fn, int v) => v == 0
      ? Uint8List(0)
      : _concat([_encodeVarint((fn << 3) | 0), _encodeVarint(v)]);

  static Uint8List _pbBytes(int fn, List<int> b) => b.isEmpty
      ? Uint8List(0)
      : _concat([
          _encodeVarint((fn << 3) | 2),
          _encodeVarint(b.length),
          Uint8List.fromList(b),
        ]);

  static Uint8List _concat(List<Uint8List> parts) {
    final total = parts.fold<int>(0, (s, p) => s + p.length);
    final out = Uint8List(total);
    var off = 0;
    for (final p in parts) {
      out.setAll(off, p);
      off += p.length;
    }
    return out;
  }

  static List<(int, Uint8List)> _pbFields(Uint8List buf) {
    final out = <(int, Uint8List)>[];
    var pos = 0;
    int readVarint() {
      var res = 0;
      var shift = 0;
      while (pos < buf.length) {
        final b = buf[pos++];
        res |= (b & 0x7F) << shift;
        if ((b & 0x80) == 0) return res;
        shift += 7;
      }
      throw const FormatException('Truncated varint');
    }

    while (pos < buf.length) {
      final tag = readVarint();
      final fn = tag >> 3;
      final wt = tag & 7;
      if (wt == 0) {
        readVarint();
      } else if (wt == 2) {
        final len = readVarint();
        out.add((fn, Uint8List.sublistView(buf, pos, pos + len)));
        pos += len;
      } else if (wt == 1) {
        pos += 8;
      } else if (wt == 5) {
        pos += 4;
      } else {
        break;
      }
    }
    return out;
  }
}

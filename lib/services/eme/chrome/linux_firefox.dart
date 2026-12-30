import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'linux_chrome.dart' show CdpSession, ChromePage;

/// Minimal W3C WebDriver BiDi client over `dart:io` [WebSocket] (zero
/// third-party dependencies, no `geckodriver` required).
///
/// Modern Firefox (115+ / 129+) speaks WebDriver BiDi directly on
/// `ws://127.0.0.1:<port>/session` when launched with
/// `--remote-debugging-port <port>`.
class BidiSession {
  final WebSocket _socket;
  int _nextId = 1;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();
  final Completer<void> _closed = Completer<void>();

  BidiSession._(this._socket) {
    _socket.listen(
      _onData,
      onDone: _onDone,
      onError: (Object _) => _onDone(),
      cancelOnError: false,
    );
  }

  static Future<BidiSession> connect(Uri webSocketUrl) async {
    final ws = await WebSocket.connect(webSocketUrl.toString());
    return BidiSession._(ws);
  }

  Stream<Map<String, dynamic>> get events => _events.stream;
  Future<void> get closed => _closed.future;

  Future<Map<String, dynamic>> send(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    _socket.add(
      jsonEncode({
        'id': id,
        'method': method,
        'params': params ?? const <String, dynamic>{},
      }),
    );
    return completer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('WebDriver BiDi $method timed out');
      },
    );
  }

  void _onData(dynamic data) {
    if (data is! String) return;
    final decoded = jsonDecode(data);
    if (decoded is! Map) return;
    final message = decoded.cast<String, dynamic>();
    final id = message['id'];
    if (id is int) {
      final completer = _pending.remove(id);
      if (completer == null) return;
      if (message['type'] == 'error') {
        completer.completeError(
          StateError(
            'WebDriver BiDi error (${message['error']}): ${message['message']}',
          ),
        );
      } else {
        final result = message['result'];
        completer.complete(
          result is Map ? result.cast<String, dynamic>() : <String, dynamic>{},
        );
      }
      return;
    }
    if (message['type'] == 'event' && !_events.isClosed) {
      _events.add(message);
    }
  }

  void _onDone() {
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('WebDriver BiDi connection closed'));
      }
    }
    _pending.clear();
    if (!_closed.isCompleted) _closed.complete();
    if (!_events.isClosed) _events.close();
  }

  Future<void> close() async {
    try {
      await _socket.close();
    } catch (_) {}
  }
}

/// A Firefox browsing context controlled via W3C WebDriver BiDi, implementing
/// the same [ChromePage] contract used by Flutify's Linux WebView login,
/// Desktop OAuth, and EME playback host.
class FirefoxPage implements ChromePage {
  final BidiSession bidi;
  late String _contextId;
  final StreamController<String> _emeEvents =
      StreamController<String>.broadcast();
  Completer<void> _loaded = Completer<void>();
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool _disposed = false;

  FirefoxPage(this.bidi) {
    _sub = bidi.events.listen(_onEvent);
  }

  @override
  CdpSession get cdp => throw UnsupportedError('Firefox uses WebDriver BiDi');

  @override
  String get sessionId => _contextId;

  @override
  Stream<String> get emeEvents => _emeEvents.stream;

  @override
  Future<void> get loaded => _loaded.future;

  @override
  Future<void> initialize() async {
    await bidi.send('session.new', {'capabilities': <String, dynamic>{}});
    await bidi.send('session.subscribe', {
      'events': ['browsingContext.load', 'script.message'],
    });
    final tree = await bidi.send('browsingContext.getTree');
    final contexts = tree['contexts'];
    if (contexts is! List || contexts.isEmpty || contexts.first is! Map) {
      throw StateError('Firefox browsing context not found');
    }
    _contextId = (contexts.first as Map)['context'] as String;

    // Mirror Chrome's `flutter_inappwebview.callHandler('emeEvent', json)`
    // bridge using a WebDriver BiDi preload script + channel argument.
    await bidi.send('script.addPreloadScript', {
      'functionDeclaration':
          '(send) => {'
          'window.flutter_inappwebview = {'
          'callHandler: function(n, d) {'
          'try { send(typeof d === "string" ? d : JSON.stringify(d)); } catch (e) {}'
          '}'
          '};'
          '}',
      'arguments': [
        {
          'type': 'channel',
          'value': {'channel': '__emeEvent'},
        },
      ],
    });
  }

  void _onEvent(Map<String, dynamic> event) {
    final method = event['method'];
    final params = event['params'];
    if (params is! Map) return;
    switch (method) {
      case 'browsingContext.load':
        if (params['context'] == _contextId && !_loaded.isCompleted) {
          _loaded.complete();
        }
      case 'script.message':
        if (params['channel'] == '__emeEvent') {
          final data = params['data'];
          if (data is Map && data['value'] is String && !_emeEvents.isClosed) {
            _emeEvents.add(data['value'] as String);
          }
        }
    }
  }

  @override
  Future<void> navigate(String url) async {
    if (_loaded.isCompleted) _loaded = Completer<void>();
    await bidi.send('browsingContext.navigate', {
      'context': _contextId,
      'url': url,
      'wait': 'complete',
    });
    if (!_loaded.isCompleted) _loaded.complete();
  }

  @override
  Future<void> evaluate(String source) async {
    await bidi.send('script.evaluate', {
      'expression': source,
      'target': {'context': _contextId},
      'awaitPromise': false,
      'userActivation': true,
    });
  }

  @override
  Future<String?> callAsync(String body) async {
    final res = await bidi.send('script.evaluate', {
      'expression': '(async()=>{ $body })()',
      'target': {'context': _contextId},
      'awaitPromise': true,
      'userActivation': true,
    });
    final remote = res['result'];
    if (remote is Map) {
      final type = remote['type'];
      if (type == 'null' || type == 'undefined') return null;
      final value = remote['value'];
      if (value == null) return null;
      return value is String ? value : value.toString();
    }
    return null;
  }

  @override
  Future<Map<String, String>> cookies(String url) async {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final res = await bidi.send('storage.getCookies');
    final list = res['cookies'];
    final out = <String, String>{};
    if (list is List) {
      for (final c in list) {
        if (c is! Map) continue;
        final name = c['name'];
        final domain = (c['domain'] as String? ?? '').toLowerCase();
        final valueObj = c['value'];
        if (name is! String || valueObj is! Map) continue;
        final value = valueObj['value'];
        if (value is! String) continue;
        if (host.isEmpty || _domainMatches(host, domain)) {
          out[name] = value;
        }
      }
    }
    return out;
  }

  Future<void> clearBrowserCookies() async {
    try {
      await bidi.send('storage.deleteCookies');
    } catch (_) {}
  }

  static bool _domainMatches(String host, String cookieDomain) {
    final clean = cookieDomain.startsWith('.')
        ? cookieDomain.substring(1)
        : cookieDomain;
    if (clean.isEmpty) return true;
    return host == clean || host.endsWith('.$clean');
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _sub?.cancel();
    if (!_emeEvents.isClosed) await _emeEvents.close();
  }
}

/// Finds and launches native Linux Firefox (or Firefox-based browsers) with
/// WebDriver BiDi enabled, Widevine EME configured, and audio autoplay allowed.
class LinuxFirefox {
  final Process process;
  final BidiSession bidi;
  final int port;
  final Directory profileDir;
  final bool isHeadless;

  LinuxFirefox._(
    this.process,
    this.bidi,
    this.port,
    this.profileDir,
    this.isHeadless,
  );

  static const List<String> _candidates = [
    'firefox',
    'firefox-esr',
    'firefox-developer-edition',
    'librewolf',
    'floorp',
    'zen-browser',
  ];

  static String? findExecutable() {
    for (final name in _candidates) {
      final found = _which(name);
      if (found != null) return found;
    }
    return null;
  }

  static bool looksLikeFirefox(String executableOrName) {
    final lower = executableOrName.toLowerCase();
    return lower.contains('firefox') ||
        lower.contains('librewolf') ||
        lower.contains('floorp') ||
        lower.contains('zen');
  }

  static String? _which(String name) {
    try {
      final result = Process.runSync('which', [name]);
      if (result.exitCode == 0) {
        final path = (result.stdout as String).trim();
        if (path.isNotEmpty) return path;
      }
    } catch (_) {}
    return null;
  }

  /// Writes `user.js` inside [profileDir] to enable Widevine EME, allow audio
  /// autoplay without user gesture, and suppress first-run dialogs.
  @visibleForTesting
  static Future<void> writeProfilePrefs(Directory profileDir) async {
    await profileDir.create(recursive: true);
    final prefs = File('${profileDir.path}${Platform.pathSeparator}user.js');
    await prefs.writeAsString(
      'user_pref("media.eme.enabled", true);\n'
      'user_pref("media.gmp-widevinecdm.enabled", true);\n'
      'user_pref("media.gmp-widevinecdm.visible", true);\n'
      'user_pref("media.autoplay.default", 0);\n'
      'user_pref("media.autoplay.blocking_policy", 0);\n'
      'user_pref("browser.shell.checkDefaultBrowser", false);\n'
      'user_pref("browser.tabs.warnOnClose", false);\n'
      'user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);\n'
      'user_pref("datareporting.policy.firstRunURL", "");\n',
      flush: true,
    );
  }

  @visibleForTesting
  static String exitMessage(int code, List<String> stderrLines) {
    final base = 'Firefox exited right after launch (code=$code)';
    final reason = stderrLines.isEmpty ? null : stderrLines.last;
    if (reason == null) return base;
    return '$base: ${reason.length > 300 ? '${reason.substring(0, 300)}…' : reason}';
  }

  static Future<int> _pickFreePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  static Future<LinuxFirefox> launch({
    required Directory profileDir,
    bool headless = false,
    bool visible = false,
    Uri? initialUrl,
    String? executable,
  }) async {
    final exe = executable ?? findExecutable();
    if (exe == null) {
      throw StateError(
        'Firefox not found; install Firefox or Chrome/Chromium for Linux WebView support',
      );
    }
    await writeProfilePrefs(profileDir);
    final port = await _pickFreePort();
    final url = initialUrl?.toString() ?? 'about:blank';
    final args = <String>[
      '--no-remote',
      '--profile',
      profileDir.path,
      '--remote-debugging-port',
      '$port',
      if (headless) '--headless',
      if (!headless && visible) ...['--width', '1080', '--height', '760'],
      url,
    ];
    final process = await Process.start(exe, args);
    unawaited(process.stdout.drain<void>());
    final stderrTail = <String>[];
    process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (line.trim().isEmpty) return;
            stderrTail.add(line.trim());
            if (stderrTail.length > 20) stderrTail.removeAt(0);
          },
          onError: (Object _) {},
          cancelOnError: false,
        );

    try {
      final bidi = await _waitBidi(process, port, stderrTail);
      return LinuxFirefox._(process, bidi, port, profileDir, headless);
    } catch (_) {
      try {
        process.kill(ProcessSignal.sigterm);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<BidiSession> _waitBidi(
    Process process,
    int port,
    List<String> stderrTail,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    final wsUri = Uri.parse('ws://127.0.0.1:$port/session');
    while (DateTime.now().isBefore(deadline)) {
      final exited = await process.exitCode.timeout(
        Duration.zero,
        onTimeout: () => -1,
      );
      if (exited != -1) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        throw StateError(exitMessage(exited, stderrTail));
      }
      try {
        return await BidiSession.connect(wsUri);
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
    throw StateError('Firefox WebDriver BiDi not ready on port $port');
  }

  Future<FirefoxPage> attachPage() async {
    final page = FirefoxPage(bidi);
    await page.initialize();
    return page;
  }

  Future<void> setVisible(bool visible) async {
    if (isHeadless) return;
    try {
      final windows = await bidi.send('browser.getClientWindows');
      final list = windows['clientWindows'];
      if (list is! List || list.isEmpty || list.first is! Map) return;
      final winId = (list.first as Map)['clientWindow'];
      if (winId is! String) return;
      await bidi.send('browser.setClientWindowState', {
        'clientWindow': winId,
        'state': visible ? 'normal' : 'minimized',
        if (visible) ...{'width': 1080, 'height': 760},
      });
    } catch (_) {}
  }

  Future<void> dispose() async {
    try {
      await bidi.close();
    } catch (_) {}
    try {
      process.kill(ProcessSignal.sigterm);
    } catch (_) {}
  }
}

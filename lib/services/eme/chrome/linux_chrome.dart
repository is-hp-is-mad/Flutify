import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

import 'linux_firefox.dart';

/// Minimal Chrome DevTools Protocol client (only the `dart:io` WebSocket, no
/// third-party dependencies).
///
/// The protocol is JSON-RPC style: `{id, method, params}` →
/// `{id, result|error}`; server-initiated events are messages without an
/// `id`. Responses are matched by id, and events are broadcast via [events].
class CdpSession {
  final WebSocket _socket;
  int _nextId = 1;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();
  final Completer<void> _closed = Completer<void>();

  CdpSession._(this._socket) {
    _socket.listen(
      _onData,
      onDone: _onDone,
      onError: (Object e) => _onDone(),
      cancelOnError: false,
    );
  }

  static Future<CdpSession> connect(Uri webSocketUrl) async {
    final ws = await WebSocket.connect(webSocketUrl.toString());
    return CdpSession._(ws);
  }

  Stream<Map<String, dynamic>> get events => _events.stream;
  Future<void> get closed => _closed.future;

  Future<Map<String, dynamic>> send(
    String method, [
    Map<String, dynamic>? params,
    String? sessionId,
  ]) {
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    _socket.add(
      jsonEncode({
        'id': id,
        'method': method,
        'params': ?params,
        'sessionId': ?sessionId,
      }),
    );
    return completer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('CDP $method timed out');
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
      if (message.containsKey('error')) {
        completer.completeError(StateError('CDP error: ${message['error']}'));
      } else {
        final result = message['result'];
        completer.complete(
          result is Map ? result.cast<String, dynamic>() : <String, dynamic>{},
        );
      }
      return;
    }
    if (!_events.isClosed) _events.add(message);
  }

  void _onDone() {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('CDP connection closed'));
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

/// A page tab managed by Chrome: runs JS, receives `__emeEvent` binding calls
/// and reads cookies.
///
/// Works over a CDP flatten session: every command carries [sessionId], and
/// events are filtered by session.
class ChromePage {
  final CdpSession cdp;
  final String sessionId;
  final StreamController<String> _emeEvents =
      StreamController<String>.broadcast();

  /// Load completion of the current document; every [navigate] swaps in a new
  /// completer, otherwise it would hit the previous document's load (running
  /// commands before the new page's scripts have run).
  Completer<void> _loaded = Completer<void>();
  bool _disposed = false;

  ChromePage._(this.cdp, this.sessionId) {
    cdp.events.listen(_onEvent);
  }

  /// Event payloads (raw strings) sent by the page via
  /// `window.__emeEvent(json)`.
  Stream<String> get emeEvents => _emeEvents.stream;

  Future<void> get loaded => _loaded.future;

  Future<Map<String, dynamic>> _send(
    String method, [
    Map<String, dynamic>? params,
  ]) => cdp.send(method, params, sessionId);

  Future<void> initialize() async {
    await _send('Page.enable');
    await _send('Runtime.enable');
    await _send('Network.enable');
    // The page forwards
    // `window.flutter_inappwebview.callHandler('emeEvent', json)` to this
    // binding, so the existing EME host page is reused (no changes to the
    // page script).
    await _send('Runtime.addBinding', {'name': '__emeEvent'});
    await _send('Page.addScriptToEvaluateOnNewDocument', {
      'source':
          'window.flutter_inappwebview={callHandler:function(n,d){'
          'try{window.__emeEvent(d)}catch(e){}}};',
    });
  }

  void _onEvent(Map<String, dynamic> event) {
    if (event['sessionId'] != sessionId) return;
    switch (event['method']) {
      case 'Page.loadEventFired':
        if (!_loaded.isCompleted) _loaded.complete();
      case 'Runtime.bindingCalled':
        final params = event['params'];
        if (params is Map && params['name'] == '__emeEvent') {
          final payload = params['payload'];
          if (payload is String && !_emeEvents.isClosed) {
            _emeEvents.add(payload);
          }
        }
      case 'Inspector.detached':
        if (!_loaded.isCompleted) {
          _loaded.completeError(StateError('Chrome page detached'));
        }
    }
  }

  Future<void> navigate(String url) {
    if (_loaded.isCompleted) _loaded = Completer<void>();
    return _send('Page.navigate', {'url': url});
  }

  /// Equivalent to the WebView's `evaluateJavascript(source)`.
  Future<void> evaluate(String source) async {
    await _send('Runtime.evaluate', {
      'expression': source,
      'userGesture': true,
      'awaitPromise': false,
    });
  }

  /// Equivalent to the WebView's `callAsyncJavaScript(functionBody:)`:
  /// runs [body] as an async function body and returns its promise's
  /// resolved value (stringified).
  Future<String?> callAsync(String body) async {
    final result = await _send('Runtime.evaluate', {
      'expression': '(async()=>{ $body })()',
      'awaitPromise': true,
      'returnByValue': true,
      'userGesture': true,
    });
    final remote = result['result'];
    if (remote is Map) {
      final value = remote['value'];
      if (value == null) return null;
      return value is String ? value : value.toString();
    }
    return null;
  }

  /// Reads all cookies for a URL (including HttpOnly, to capture `sp_dc`).
  Future<Map<String, String>> cookies(String url) async {
    final result = await _send('Network.getCookies', {
      'urls': [url],
    });
    final list = result['cookies'];
    final out = <String, String>{};
    if (list is List) {
      for (final c in list) {
        if (c is Map && c['name'] is String && c['value'] is String) {
          out[c['name'] as String] = c['value'] as String;
        }
      }
    }
    return out;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (!_emeEvents.isClosed) await _emeEvents.close();
  }
}

/// Finds and launches Google Chrome / Chromium (with Widevine), sets up the
/// CDP session and manages window visibility.
class LinuxChrome {
  final Process process;
  final CdpSession browser;
  final int port;
  final Directory userDataDir;
  final bool _headless;

  LinuxChrome._(
    this.process,
    this.browser,
    this.port,
    this.userDataDir,
    this._headless,
  );

  /// Whether to run with `--headless=new` (no window).
  bool get isHeadless => _headless;

  /// Candidate browser executables (preferring Google Chrome, which ships
  /// Widevine).
  static const List<String> _candidates = [
    'google-chrome',
    'google-chrome-stable',
    'chromium',
    'chromium-browser',
    'brave-browser',
    'microsoft-edge',
  ];

  static String? findExecutable() {
    for (final name in _candidates) {
      final found = _which(name);
      if (found != null) return found;
    }
    return null;
  }

  /// Error message when Chrome exits right after launch: includes the stderr
  /// line that best explains why.
  @visibleForTesting
  static String exitMessage(int code, List<String> stderrLines) {
    final base = 'Chrome exited right after launch (code=$code)';
    String? reason;
    for (final line in stderrLines.reversed) {
      final lower = line.toLowerCase();
      if (lower.contains('error') ||
          lower.contains('fatal') ||
          lower.contains('not supported')) {
        reason = line;
        break;
      }
    }
    reason ??= stderrLines.isEmpty ? null : stderrLines.last;
    if (reason == null) return base;
    // Strip Chrome's log prefix `[pid:tid:time:ERROR:file(line)] ` and keep
    // only the message.
    final stripped = reason.replaceFirst(RegExp(r'^\[[^\]]*\]\s*'), '');
    final text = stripped.isEmpty ? reason : stripped;
    return '$base: ${text.length > 300 ? '${text.substring(0, 300)}…' : text}';
  }

  /// Whether to add `--no-sandbox`: when running as root (effective UID 0) or
  /// when `FLUTIFY_CHROME_NO_SANDBOX=1` is set.
  /// Chrome refuses to run as root with the sandbox, and exits right away
  /// without it.
  static bool needsNoSandbox({
    Map<String, String>? environment,
    String? procStatus,
  }) {
    final env = environment ?? Platform.environment;
    if (env['FLUTIFY_CHROME_NO_SANDBOX'] == '1') return true;
    String? status = procStatus;
    if (status == null) {
      try {
        status = File('/proc/self/status').readAsStringSync();
      } catch (_) {
        return false;
      }
    }
    return effectiveUidFromProcStatus(status) == 0;
  }

  /// Gets the effective UID (second column) from the `Uid:` line of
  /// `/proc/self/status`; null if unavailable.
  @visibleForTesting
  static int? effectiveUidFromProcStatus(String status) {
    for (final line in const LineSplitter().convert(status)) {
      if (!line.startsWith('Uid:')) continue;
      final fields = line.substring(4).trim().split(RegExp(r'\s+'));
      if (fields.length < 2) return null;
      return int.tryParse(fields[1]);
    }
    return null;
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

  /// Launches Chrome and connects to the browser-level CDP.
  ///
  /// When [headless] is true, uses `--headless=new`; otherwise opens a window
  /// whose visibility [visible] controls (moved off-screen when hidden).
  /// Playback needs a real window to produce sound, and login needs a visible
  /// window.
  static Future<LinuxChrome> launch({
    required Directory userDataDir,
    bool headless = false,
    bool visible = false,
    Uri? initialUrl,
    String? executable,
  }) async {
    final exe = executable ?? findExecutable();
    if (exe == null) {
      throw StateError(
        'Chrome / Chromium not found; Widevine full-track playback is unavailable',
      );
    }
    await userDataDir.create(recursive: true);
    // A persistent profile keeps the DevToolsActivePort written by the
    // previous run; if it isn't deleted, _waitDevTools reads the stale port
    // right away and connects to a closed port (Connection refused).
    try {
      File('${userDataDir.path}/DevToolsActivePort').deleteSync();
    } catch (_) {}
    final url = initialUrl?.toString() ?? 'about:blank';
    final args = <String>[
      '--user-data-dir=${userDataDir.path}',
      // Let the OS assign the port and write it to DevToolsActivePort: Chrome
      // doesn't write that file when the port is fixed.
      '--remote-debugging-port=0',
      '--remote-allow-origins=*',
      '--no-first-run',
      '--no-default-browser-check',
      '--disable-background-timer-throttling',
      '--disable-backgrounding-occluded-windows',
      '--disable-renderer-backgrounding',
      '--autoplay-policy=no-user-gesture-required',
      '--disable-features=HardwareMediaKeyHandling,MediaSessionService,CalculateNativeWinOcclusion',
      // When running as root, Chrome refuses to enable the sandbox and exits
      // right away (code=1), so the login window can't open (issue #111).
      if (needsNoSandbox()) '--no-sandbox',
      if (headless) ...[
        '--headless=new',
        url,
      ] else ...[
        if (visible)
          '--window-size=1080,760'
        else ...[
          '--window-position=-32000,-32000',
          '--window-size=240,200',
        ],
        '--app=$url',
      ],
    ];
    final process = await Process.start(exe, args);
    unawaited(process.stdout.drain<void>());
    // Keep the last few stderr lines: when Chrome exits right after launch,
    // the reason is only written there (e.g. running as root without
    // --no-sandbox).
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
      final endpoint = await _waitDevTools(process, userDataDir, stderrTail);
      final browser = await CdpSession.connect(endpoint.wsUrl);
      return LinuxChrome._(
        process,
        browser,
        endpoint.port,
        userDataDir,
        headless,
      );
    } catch (_) {
      // Launch/connect failed: kill the process just started so no orphaned
      // Chrome is left behind (the root cause of duplicate windows/processes)
      try {
        process.kill(ProcessSignal.sigterm);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<({int port, Uri wsUrl})> _waitDevTools(
    Process process,
    Directory userDataDir,
    List<String> stderrTail,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    while (DateTime.now().isBefore(deadline)) {
      final exited = await process.exitCode.timeout(
        Duration.zero,
        onTimeout: () => -1,
      );
      if (exited != -1) {
        // Wait for the last stderr lines to be read, then put the reason in
        // the error message.
        await Future<void>.delayed(const Duration(milliseconds: 200));
        throw StateError(exitMessage(exited, stderrTail));
      }
      try {
        final file = File('${userDataDir.path}/DevToolsActivePort');
        if (await file.exists()) {
          final lines = await file.readAsLines();
          if (lines.length >= 2 && lines[1].isNotEmpty) {
            final port = int.tryParse(lines[0].trim());
            if (port != null) {
              return (
                port: port,
                wsUrl: Uri.parse('ws://127.0.0.1:$port${lines[1].trim()}'),
              );
            }
          }
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw StateError('Chrome DevTools not ready');
  }

  Future<List<({String targetId, String? url})>> _pageTargets() async {
    final res = await browser.send('Target.getTargets');
    final infos = res['targetInfos'];
    final out = <({String targetId, String? url})>[];
    if (infos is List) {
      for (final t in infos) {
        if (t is Map && t['type'] == 'page' && t['targetId'] is String) {
          out.add((
            targetId: t['targetId'] as String,
            url: t['url'] as String?,
          ));
        }
      }
    }
    return out;
  }

  Future<ChromePage> _attach(String targetId) async {
    final attached = await browser.send('Target.attachToTarget', {
      'targetId': targetId,
      'flatten': true,
    });
    final sessionId = attached['sessionId'];
    if (sessionId is! String || sessionId.isEmpty) {
      throw StateError('Failed to attach to the Chrome page');
    }
    final page = ChromePage._(browser, sessionId);
    await page.initialize();
    return page;
  }

  /// Attaches to an existing page tab in Chrome (the one opened at launch by
  /// `--app=<url>`).
  Future<ChromePage> attachPage() async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (DateTime.now().isBefore(deadline)) {
      final targets = await _pageTargets();
      if (targets.isNotEmpty) return _attach(targets.first.targetId);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw StateError('Chrome page not found');
  }

  /// Opens a new tab.
  Future<ChromePage> newPage({String url = 'about:blank'}) async {
    final created = await browser.send('Target.createTarget', {'url': url});
    final targetId = created['targetId'];
    if (targetId is! String) throw StateError('Failed to create a Chrome tab');
    return _attach(targetId);
  }

  /// Shows / hides the window (hiding moves it off-screen, so minimizing
  /// doesn't throttle audio).
  Future<void> setVisible(bool visible) async {
    if (_headless) return;
    try {
      final targets = await _pageTargets();
      if (targets.isEmpty) return;
      final info = await browser.send('Browser.getWindowForTarget', {
        'targetId': targets.first.targetId,
      });
      final windowId = info['windowId'];
      if (windowId is! int) return;
      await browser.send('Browser.setWindowBounds', {
        'windowId': windowId,
        'bounds': visible
            ? {
                'windowState': 'normal',
                'left': 120,
                'top': 90,
                'width': 1080,
                'height': 760,
              }
            : {
                'windowState': 'normal',
                'left': -32000,
                'top': -32000,
                'width': 240,
                'height': 200,
              },
      });
    } catch (_) {}
  }

  Future<void> dispose() async {
    try {
      await browser.close();
    } catch (_) {}
    try {
      process.kill(ProcessSignal.sigterm);
    } catch (_) {}
  }
}

/// A managed Linux browser instance shared across the process: supports both
/// Google Chrome / Chromium (CDP) and native Firefox (WebDriver BiDi).
///
/// Playback and Linux web login share it: after one login the profile
/// persists, so playback doesn't need to log in again; the same page
/// navigates as needed between the "EME playback page (hidden)" and the
/// "Spotify login page (visible)".
class LinuxChromeManager {
  LinuxChromeManager._();

  static final LinuxChromeManager instance = LinuxChromeManager._();

  LinuxChrome? _chrome;
  LinuxFirefox? _firefox;
  ChromePage? _page;
  Future<void>? _starting;

  bool get isRunning => _chrome != null || _firefox != null;

  bool? get _currentHeadless => _chrome?.isHeadless ?? _firefox?.isHeadless;

  /// Whether to use windowless headless mode.
  /// Headless by default (no window, audio still goes to the system); always
  /// windowed when [visible] needs a window.
  /// Set `FLUTIFY_CHROME_WINDOW=1` (or the old `FLUTIFY_CHROME_HEADLESS=0`)
  /// to force windowed mode for debugging.
  static bool _desiredHeadless(bool visible) {
    if (visible) return false;
    final forceWindow =
        Platform.environment['FLUTIFY_CHROME_WINDOW'] == '1' ||
        Platform.environment['FLUTIFY_CHROME_HEADLESS'] == '0';
    return !forceWindow;
  }

  /// Gets the shared page (without navigating); [visible] controls whether
  /// the window is visible.
  /// Lets the playback side subscribe to page events before navigating, so
  /// events during loading aren't missed.
  Future<ChromePage> open({required bool visible}) async {
    // Rebuild when the run mode differs (headless <-> windowed): different
    // modes can't reuse the same process.
    if (isRunning && _currentHeadless != _desiredHeadless(visible)) {
      await dispose();
    }
    // The previous launch only got halfway (process running, page not
    // attached): clean it up first, so a broken state isn't reused or a
    // second process started.
    if (isRunning && _page == null) {
      await dispose();
    }
    if (isRunning && _page != null && !await _isAlive()) {
      await dispose();
    }
    if (!isRunning) {
      _starting ??= _launch(visible);
      try {
        await _starting;
      } finally {
        _starting = null;
      }
    }
    await setVisible(visible);
    return _page!;
  }

  /// Gets the shared page and loads [url]; [visible] controls whether the
  /// window is visible.
  Future<ChromePage> page(Uri url, {required bool visible}) async {
    final page = await open(visible: visible);
    await page.navigate(url.toString());
    await page.loaded.timeout(const Duration(seconds: 20), onTimeout: () {});
    return page;
  }

  /// Reads all cookies of the current page for [url] (including HttpOnly).
  Future<Map<String, String>> cookies(String url) async {
    final page = _page;
    if (page == null) return const {};
    return page.cookies(url);
  }

  Future<void> setVisible(bool visible) async {
    await _chrome?.setVisible(visible);
    await _firefox?.setVisible(visible);
  }

  /// Clears all cookies of the shared browser (clears sp_dc on logout).
  Future<void> clearBrowserCookies() async {
    final page = _page;
    if (page == null) return;
    if (page is FirefoxPage) {
      await page.clearBrowserCookies();
      return;
    }
    try {
      await page.cdp.send('Network.clearBrowserCookies');
    } catch (_) {}
  }

  Future<bool> _isAlive() async {
    final proc = _chrome?.process ?? _firefox?.process;
    if (proc == null) return false;
    try {
      return await proc.exitCode.timeout(Duration.zero, onTimeout: () => -1) ==
          -1;
    } catch (_) {
      return false;
    }
  }

  Future<void> _launch(bool visible) async {
    final supportPath = (await getApplicationSupportDirectory()).path;
    final headless = _desiredHeadless(visible);
    final browserPref = (Platform.environment['FLUTIFY_LINUX_BROWSER'] ?? '')
        .trim();

    final bool useFirefox;
    String? explicitExe;
    if (browserPref.isNotEmpty) {
      if (browserPref.toLowerCase() == 'firefox') {
        useFirefox = true;
      } else if (browserPref.toLowerCase() == 'chrome' ||
          browserPref.toLowerCase() == 'chromium') {
        useFirefox = false;
      } else {
        explicitExe = browserPref;
        useFirefox = LinuxFirefox.looksLikeFirefox(browserPref);
      }
    } else {
      final chromeExe = LinuxChrome.findExecutable();
      if (chromeExe != null) {
        useFirefox = false;
        explicitExe = chromeExe;
      } else {
        final firefoxExe = LinuxFirefox.findExecutable();
        if (firefoxExe != null) {
          useFirefox = true;
          explicitExe = firefoxExe;
        } else {
          throw StateError(
            'Chrome / Chromium / Firefox not found; install one for Linux WebView login and EME playback',
          );
        }
      }
    }

    if (useFirefox) {
      final override = Platform.environment['FLUTIFY_FIREFOX_PROFILE_DIR'];
      final dir = override != null && override.isNotEmpty
          ? Directory(override)
          : Directory('$supportPath/firefox-eme-profile');
      final firefox = await LinuxFirefox.launch(
        profileDir: dir,
        headless: headless,
        visible: visible,
        initialUrl: Uri.parse('about:blank'),
        executable: explicitExe,
      );
      _firefox = firefox;
      try {
        _page = await firefox.attachPage();
      } catch (_) {
        await firefox.dispose();
        _firefox = null;
        _page = null;
        rethrow;
      }
      return;
    }

    final override = Platform.environment['FLUTIFY_CHROME_PROFILE_DIR'];
    final dir = override != null && override.isNotEmpty
        ? Directory(override)
        : Directory('$supportPath/chrome-eme-profile');
    final chrome = await LinuxChrome.launch(
      userDataDir: dir,
      headless: headless,
      visible: visible,
      initialUrl: Uri.parse('about:blank'),
      executable: explicitExe,
    );
    _chrome = chrome;
    try {
      _page = await chrome.attachPage();
    } catch (_) {
      await chrome.dispose();
      _chrome = null;
      _page = null;
      rethrow;
    }
  }

  Future<void> dispose() async {
    await _chrome?.dispose();
    await _firefox?.dispose();
    _chrome = null;
    _firefox = null;
    _page = null;
  }
}

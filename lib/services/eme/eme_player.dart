import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

import '../../core/platform/flutify_platform.dart';
import '../../core/rust_core.dart';
import '../../models/equalizer.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../audio/audio_engine.dart';
import '../media_controls/system_media_controls.dart'
    show
        MediaButton,
        MediaButtonEvent,
        MediaControlEvent,
        MediaSeekEvent,
        MediaTrackInfo;
import '../network/http2_client.dart';
import 'chrome/linux_chrome.dart';
import 'eme_loopback_server.dart';
import 'eme_page_html.dart';
import 'fairplay.dart';
import 'license_client.dart';
import 'webview_runtime.dart';

export 'eme_page_html.dart';

/// EME player: does Widevine decryption + playback in a **hidden 1×1
/// WebView2** (a blank local page + HLS.js, loading no Spotify frontend at
/// all). Overhead ≈ one blank page + one AAC decode, with no rendering cost.
///
/// Why HLS.js instead of hand-written MSE: Spotify's fMP4 has a "clear lead-in
/// + encrypted rest" structure, and feeding MSE by hand makes Chromium lose
/// the per-sample encryption info (stalling at the encryption boundary at
/// 9.5s). HLS.js is the same engine the Web Player uses; it feeds segments
/// correctly by EXT-X-MAP/BYTERANGE and handles EME, and plays whole tracks
/// in testing.
///
/// How it works:
/// - Dart starts a tiny HTTP server on 127.0.0.1 (a secure context) that
///   serves the page, HLS.js, the localized m3u8, the encrypted m4a (with
///   Range support, so HLS.js can fetch segments by BYTERANGE) and the
///   license/certificate proxy;
/// - The page loads the local m3u8 with HLS.js → EME issues a license request
///   → proxied by Dart to Spotify → keys installed → playback;
/// - Keys never leave the CDM; the page makes zero external network requests
///   (everything goes through 127.0.0.1).
class EmePlayer {
  late final EmeLoopbackServer _loopback = EmeLoopbackServer(
    httpClient: _httpClient,
    isDisposed: () => _disposed,
    playGen: () => _playGen,
    emePageHtml: () => Platform.isIOS
        ? emePageHtml.replaceFirst('<html>', '<html data-ios>')
        : emePageHtml,
    hlsJsSource: () => hlsJsSource,
    localM3u8: () => _localM3u8,
    audioFile: () => _audioFile,
    licensePoster: () => _licensePoster,
    certFetcher: () => _certFetcher,
    fairPlayMode: () => _fairPlayMode,
    onRelayError: (name, error, webSignInSuggested) {
      final throttled = error is LicenseHttpException && error.isThrottled;
      final refused = error is LicenseHttpException && error.isRefused;
      final outdated =
          refused && WebViewRuntime.isOutdated(webViewVersion, DateTime.now());
      if (outdated && lastError == null) {
        debugPrint('[eme] WebView2 $webViewVersion 太旧，可能是许可被拒的原因');
      }
      lastError ??= EmePlaybackException(
        '$name 中转失败：$error',
        webSignInSuggested: webSignInSuggested,
        licenseThrottled: throttled,
        licenseRefused: refused,
        outdatedWebView: outdated ? webViewVersion : null,
        cause: error,
      );
      if (throttled) _noteThrottled();
      _stateController.add(EmePlayerState.error);
    },
  );
  int _metadataRevision = 0;
  MediaTrackInfo? _nowPlaying;

  void updateNowPlaying(MediaTrackInfo? track, String? artworkPath) {
    if (_disposed) return;
    _nowPlaying = track;
    _metadataRevision++;
    _loopback.setArtwork(_metadataRevision, artworkPath);
    final controller = _controller;
    if (controller != null && _pageReady.isCompleted) {
      unawaited(_syncNowPlaying(controller));
    }
  }

  // Metadata is best-effort. A page rebuild replays the latest snapshot,
  // and an unavailable media session must never interrupt audio playback.
  Future<void> _syncNowPlaying(InAppWebViewController controller) async {
    final track = _nowPlaying;
    try {
      await controller
          .callAsyncJavaScript(
            functionBody: 'window.flutifyNowPlaying(metadata); return true;',
            arguments: {
              'metadata': {
                'revision': _metadataRevision,
                'title': track?.title ?? '',
                'artist': track?.artist ?? '',
                'album': track?.album ?? '',
                'artwork': _loopback.artworkPath ?? '',
              },
            },
          )
          .timeout(controlTimeout);
    } catch (_) {
      debugPrint('[ios-media] metadata update unavailable');
    }
  }

  /// Refresh only the existing session. A suspended page must not block
  /// playback or be considered stalled just because Control Center opened.
  Future<void> refreshIosMediaControls() async {
    final controller = _controller;
    if (_disposed || controller == null || !_pageReady.isCompleted) return;
    try {
      await controller
          .evaluateJavascript(
            source: 'window.flutifyRefreshMediaControls($_playGen)',
          )
          .timeout(controlTimeout);
    } catch (_) {
      // The next playing event will restore the handlers on the active page.
    }
  }

  InAppWebViewController? _controller;
  HeadlessInAppWebView? _headless;

  /// Linux: uses the system Chrome (with Widevine) instead of a headless
  /// WebView2/WKWebView.
  /// The page is still the same local EME host page, communicating through a
  /// `flutter_inappwebview` compatibility layer injected via CDP.
  ChromePage? _chromePage;
  StreamSubscription<String>? _chromeSub;
  Future<void>? _chromeStarting;

  /// Load completion of the current headless WebView's page (replaced when
  /// [_restartWebView] rebuilds it).
  Completer<void> _pageReady = Completer<void>();

  /// Upper bound for waiting on the page load and on the "start playback" JS
  /// call.
  static const Duration pageReadyTimeout = Duration(seconds: 15);

  /// Upper bound for control commands like pause / resume / seek / volume: a
  /// track change awaits a pause first, so a stuck page must never hang the
  /// whole player with it.
  static const Duration controlTimeout = Duration(seconds: 3);

  /// The Widevine provision URL comes from the CDM; only official
  /// provisioning hosts are allowed.
  /// Arbitrary HTTPS URLs are not accepted, so the local loopback server
  /// can't be abused as an SSRF proxy.
  static const Set<String> allowedProvisionHosts =
      EmeLoopbackServer.allowedProvisionHosts;

  /// A page or JS call has timed out: the page JS is stuck (the headless
  /// WKWebView on macOS freezes entirely when not attached to the main
  /// window). Control commands are dropped, and the next [play] rebuilds the
  /// WebView first.
  bool _webViewStalled = false;
  bool _syncingPosition = false;
  bool _hasPlayedOnIos = false;
  bool _rebindBeforePlay = false;

  /// License requests rate-limited in a row, with nothing played in between.
  int _throttledInARow = 0;

  /// The rate limit has held for [throttledRebuildAfter] tracks in a row: the
  /// next [play] rebuilds the page first, once per streak.
  bool _rebuildAfterThrottle = false;

  /// How many rate-limited license requests in a row make the next [play]
  /// rebuild the page.
  ///
  /// Restarting the app has been seen to clear a rate limit that otherwise
  /// stayed. A restart replaces the network connection (the license client
  /// covers that by trying other endpoints), the in-memory cooldown, and this
  /// page with its CDM sessions; rebuilding the page covers the last one.
  static const int throttledRebuildAfter = 3;

  void _noteThrottled() {
    if (++_throttledInARow != throttledRebuildAfter) return;
    _rebuildAfterThrottle = true;
    debugPrint('[eme] license 连续 $throttledRebuildAfter 次被限流，下次播放前重建播放页面');
  }

  /// Whether the next [play] will rebuild the page because of a rate-limit
  /// streak (for tests).
  @visibleForTesting
  bool get rebuildsAfterThrottle => _rebuildAfterThrottle;

  /// The last volume set: every song creates a new audio element (default
  /// 1.0), so it's sent along with the call when playback starts.
  double _volume = 1.0;

  /// The encrypted audio file and localized playlist currently served.
  File? _audioFile;
  String? get currentAudioPath => _audioFile?.path;
  Future<void> clearBrowserCache() async {
    final chrome = _chromePage;
    if (chrome != null) {
      try {
        await chrome.cdp.send('Network.clearBrowserCache');
      } catch (_) {}
      return;
    }
    if (_controller == null) return;
    if (Platform.isWindows) {
      await _controller!.callDevToolsProtocolMethod(
        methodName: 'Network.clearBrowserCache',
      );
    } else {
      await InAppWebViewController.clearAllCache();
    }
  }

  String? _localM3u8;

  /// Static asset contents (hls.js and the certificate), injected by [play].
  static String?
  hlsJsSource; // hls.min.js contents (asset, read once at launch)

  // ---- playback state stream ----
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration>.broadcast();
  final _stateController = StreamController<EmePlayerState>.broadcast();
  final _mediaControls = StreamController<MediaControlEvent>.broadcast();

  Stream<MediaControlEvent> get mediaControlEvents => _mediaControls.stream;

  Stream<Duration> get positionStream => _positionController.stream;
  Stream<Duration> get durationStream => _durationController.stream;
  Stream<EmePlayerState> get stateStream => _stateController.stream;

  /// Details of the most recent error (why the license exchange failed /
  /// HLS.js fatal details, etc.).
  /// Cleared on [play]; read and reported by the layer above
  /// (EmeAudioEngine) when it gets an error state event.
  EmePlaybackException? lastError;

  /// Playback generation: incremented on every [play] /
  /// [serveHlsForNative].
  /// Proxy requests record the generation on entry, and page events (error
  /// etc.) carry it; a changed generation means a leftover from the previous
  /// track (an in-flight license / certificate request of the previous track
  /// failing late during fast track changes). Such requests only get a 500,
  /// with no error recorded and no error state emitted; otherwise the new
  /// track would be wrongly marked as failed / skipped.
  int _playGen = 0;
  int _intentRevision = 0;
  bool _wantsPlay = false;
  bool _disposed = false;

  /// The current playback generation.
  int get playGeneration => _playGen;

  /// Starts a new playback generation: increments it and clears the previous
  /// track's error.
  void _beginGeneration() {
    _playGen++;
    lastError = null;
  }

  /// The startup probe found Widevine / the CDM unavailable (probed once on
  /// page load).
  /// Later playback errors are then classified as "device lacks Widevine"
  /// (retrying is pointless).
  bool _widevineUnavailable = false;

  /// The startup probe found FairPlay unavailable (same error classification
  /// as when [play] is passed fairPlay).
  bool _fairPlayUnavailable = false;

  /// Whether the current track uses FairPlay (macOS / iOS): affects the
  /// playlist shape and error classification.
  bool _fairPlayMode = false;

  /// For tests: switches to FairPlay error classification without going
  /// through the WebView ([play]).
  @visibleForTesting
  set fairPlayModeForTesting(bool value) => _fairPlayMode = value;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration get position => _position;
  Duration get duration => _duration;

  /// License proxy (Dart forwards it to Spotify).
  Future<Uint8List> Function(Uint8List request)? _licensePoster;
  Future<Uint8List> Function()? _certFetcher;

  /// Shared HTTP client for the provision proxy (respects the global
  /// HttpOverrides / NetworkProxy).
  /// Background: on some devices the Widevine CDM needs provisioning, but the
  /// CDM's built-in Google provisioning address is blocked on the user's
  /// network (silent retries, never returning), so the native player's
  /// provision requests go to the local loopback instead and are sent out
  /// from here under the app's proxy policy.
  final http.Client _httpClient = appHttpClient();

  String get _origin => _loopback.origin;

  /// Custom WebView2 environment: disables the autoplay gesture requirement
  /// (the hidden page has no user gesture).
  static Future<WebViewEnvironment?>? _webViewEnvironment;

  /// The custom environment once created (available after
  /// [ensureEnvironment]), used by default by buildHiddenView.
  static WebViewEnvironment? cachedEnvironment;

  /// Callback after [ensureEnvironment] creates the environment (e.g. to hand
  /// the same environment to the region-check gate for reuse).
  static void Function(WebViewEnvironment? environment)? environmentReady;

  /// Clear the same cookie store used by login and EME, including HttpOnly
  /// cookies. Do not remove CDM data or an external browser's profile.
  static Future<void> clearSessionCookies() async {
    if (Platform.isLinux && !FlutifyPlatform.isOhos) {
      await LinuxChromeManager.instance.clearBrowserCookies();
      return;
    }
    if (!FlutifyPlatform.supportsInAppWebView) return;
    if (FlutifyPlatform.isOhos) {
      // ArkWeb rejects cookie calls until its engine is loaded, and a sign-out
      // may well happen before any page was opened. Asking for the user agent
      // loads it.
      try {
        await InAppWebViewController.getDefaultUserAgent();
      } catch (_) {}
    }
    final environment = await ensureEnvironment();
    final cleared = await CookieManager.instance(
      webViewEnvironment: environment,
    ).deleteAllCookies();
    // Android's callback reports whether any cookies were removed; false is
    // also the normal result for an already empty store.
    if (!cleared && !Platform.isAndroid) {
      throw StateError('WebView Cookie 清理失败，请重试');
    }
  }

  /// Closes the background Chrome before exit (used for full-track playback
  /// on Linux; no-op if not started).
  static Future<void> disposeExternalBrowser() =>
      LinuxChromeManager.instance.dispose();

  /// WebView2 user data folder: next to the exe by default
  /// (`Flutify.exe.WebView2`), unchanged to keep existing data; when the app
  /// is installed in a read-only folder (e.g. Program Files) it goes to
  /// %LOCALAPPDATA% instead, otherwise the WebView can't be created and the
  /// login page can't read cookies.
  static String? _userDataFolder() {
    final dir = File(Platform.resolvedExecutable).parent;
    try {
      final probe = File(
        '${dir.path}${Platform.pathSeparator}.flutify_write_probe',
      );
      probe.writeAsStringSync('');
      probe.deleteSync();
      return null;
    } on FileSystemException {
      final local = Platform.environment['LOCALAPPDATA'];
      if (local == null || local.isEmpty) return null;
      return '$local${Platform.pathSeparator}Flutify${Platform.pathSeparator}WebView2';
    }
  }

  /// Call once as early as possible after runApp (before any WebView is
  /// created).
  static Future<WebViewEnvironment?> ensureEnvironment() {
    return _webViewEnvironment ??= () async {
      if (!Platform.isWindows) return null;
      try {
        final env = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(
            userDataFolder: _userDataFolder(),
            additionalBrowserArguments:
                '--autoplay-policy=no-user-gesture-required '
                '--disable-features=HardwareMediaKeyHandling',
          ),
        );
        cachedEnvironment = env;
        environmentReady?.call(env);
        unawaited(_readWebViewVersion());
        return env;
      } catch (e) {
        debugPrint('[eme] 自定义 WebView 环境创建失败，用默认环境: $e');
        return null;
      }
    }();
  }

  /// The installed WebView2 version (Windows only); null until it is read.
  @visibleForTesting
  static String? webViewVersion;

  static Future<void> _readWebViewVersion() async {
    try {
      webViewVersion = await WebViewEnvironment.getAvailableVersion();
      debugPrint('[eme] WebView2 $webViewVersion');
    } catch (e) {
      debugPrint('[eme] 读取 WebView2 版本失败: $e');
    }
  }

  /// Prepares the local HTTP server ahead of playback when needed.
  Future<void> init() => _ensureServer();

  /// Starts a headless WebView2 (outside the widget tree → window resizing /
  /// layout changes don't affect playback, and there's zero rendering cost).
  Future<void> start() async {
    await _ensureServer();
    if (_disposed) return;
    // Linux has no flutter_inappwebview: use the system Chrome (with
    // Widevine) + CDP instead.
    if (Platform.isLinux) return _startChrome();
    if (_headless != null) return;
    // Callbacks only accept pages of their own generation: a late load event
    // from the old WebView after a rebuild must not mark the new page ready
    final ready = _pageReady;
    // WebKit can fail before run() returns. The playback waiter below
    // still receives the error even if no listener was attached yet.
    ready.future.ignore();
    final headless = HeadlessInAppWebView(
      webViewEnvironment: cachedEnvironment,
      initialUrlRequest: URLRequest(url: WebUri('$_origin/eme')),
      initialSettings: InAppWebViewSettings(
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: Platform.isIOS,
      ),
      onWebViewCreated: (controller) {
        if (_disposed || !identical(ready, _pageReady)) return;
        _controller = controller;
        controller.addJavaScriptHandler(
          handlerName: 'emeEvent',
          callback: (args) {
            if (identical(ready, _pageReady)) _onJsEvent(args);
            return null;
          },
        );
      },
      // Android WebView: Widevine needs the app to explicitly grant "protected
      // media ID", otherwise requestMediaKeySystemAccess fails outright.
      // Only this one is allowed; everything else (camera / microphone etc.) is
      // denied. WebView2 doesn't go through here.
      onPermissionRequest: (_, request) async {
        final drm = request.resources.contains(
          PermissionResourceType.PROTECTED_MEDIA_ID,
        );
        debugPrint(
          '[eme] 权限请求 ${request.resources.map((r) => r.toNativeValue()).join(',')} → ${drm ? '允许' : '拒绝'}',
        );
        return PermissionResponse(
          resources: drm
              ? [PermissionResourceType.PROTECTED_MEDIA_ID]
              : const [],
          action: drm
              ? PermissionResponseAction.GRANT
              : PermissionResponseAction.DENY,
        );
      },
      onLoadStop: (controller, _) {
        if (_disposed || !identical(ready, _pageReady)) return;
        if (!ready.isCompleted) ready.complete();
        if (Platform.isIOS && identical(ready, _pageReady)) {
          unawaited(_syncNowPlaying(controller));
        }
        _live.add(this);
        unawaited(
          _allowOutputSelection(controller).then((_) => _applyOutputLabel()),
        );
      },
      onReceivedError: (_, request, error) {
        if ((request.isForMainFrame ?? true) && !ready.isCompleted) {
          ready.completeError(
            _PlayerPageLoadError(error.type, error.description),
          );
        }
      },
      onConsoleMessage: (_, msg) {
        if (msg.messageLevel == ConsoleMessageLevel.ERROR) {
          debugPrint('[eme-js] ${msg.message}');
        }
      },
    );
    _headless = headless;
    try {
      await headless.run();
    } catch (_) {
      _headless = null;
      _controller = null;
      try {
        await headless.dispose();
      } catch (_) {}
      rethrow;
    }
  }

  /// Linux: opens the local EME host page in the system Chrome and exchanges
  /// events and commands over CDP.
  Future<void> _startChrome() {
    if (_chromePage != null) return Future.value();
    // Merge concurrent calls (init + retry) into one launch, so multiple
    // Chromes aren't started.
    return _chromeStarting ??= _doStartChrome().whenComplete(
      () => _chromeStarting = null,
    );
  }

  Future<void> _doStartChrome() async {
    debugPrint('[eme] 启动 Chrome EME 宿主：$_origin/eme');
    final ready = _pageReady;
    // Subscribe to page events before navigating, so events during loading
    // (EME hook / Widevine probe) aren't missed.
    final page = await LinuxChromeManager.instance.open(visible: false);
    _chromePage = page;
    await _chromeSub?.cancel();
    _chromeSub = page.emeEvents.listen((payload) => _onJsEvent([payload]));
    try {
      await page.navigate('$_origin/eme');
      await page.loaded.timeout(pageReadyTimeout);
    } catch (e) {
      if (!ready.isCompleted) ready.completeError(e);
      rethrow;
    }
    if (identical(ready, _pageReady) && !ready.isCompleted) ready.complete();
  }

  /// Drops the stuck Chrome page and reloads it (called by [play] when it
  /// sees [_webViewStalled]).
  Future<void> _restartChrome() async {
    final page = _chromePage;
    if (page == null) return _startChrome();
    _pageReady = Completer<void>();
    await page.navigate('$_origin/eme');
    await page.loaded.timeout(pageReadyTimeout, onTimeout: () {});
    if (!_pageReady.isCompleted) _pageReady.complete();
  }

  /// Drops the stuck headless WebView and builds a new one (called by [play]
  /// when it sees [_webViewStalled]).
  /// On macOS the headless WKWebView only attaches to the main window that
  /// exists at the moment it's created; when the user presses play again the
  /// window is usually in front, so a rebuild can attach. The audio element
  /// on the old page is destroyed together with the WebView.
  Future<void> _restartWebView() async {
    if (Platform.isLinux) return _restartChrome();
    final old = _headless;
    _fairPlayUnavailable = false;
    _headless = null;
    _controller = null;
    _pageReady = Completer<void>();
    try {
      await old?.dispose();
    } catch (e) {
      debugPrint('[eme] 释放旧 WebView 失败（忽略）: $e');
    }
    await start();
  }

  /// Waits for the current page to be ready (both WebView and Chrome); a
  /// timeout / load failure is recorded as stuck, and the next [play]
  /// rebuilds.
  Future<void> _ensurePageReady() async {
    try {
      await _pageReady.future.timeout(pageReadyTimeout);
    } on TimeoutException {
      _webViewStalled = true;
      throw const EmePlaybackException('全曲播放页面未就绪（页面无响应）');
    } catch (_) {
      _webViewStalled = true;
      rethrow;
    }
  }

  /// Waits for the current page to be ready and gets the WebView controller;
  /// only used on the WebView path.
  Future<InAppWebViewController> _readyController() async {
    await _ensurePageReady();
    final c = _controller;
    if (c == null) {
      _webViewStalled = true;
      throw StateError('EME WebView 未创建');
    }
    return c;
  }

  Future<void> _ensureServer() => _loopback.ensureStarted();

  /// A paused app is suspended in the background, and iOS may take the
  /// listener's socket away meanwhile. The page then stays loaded but every
  /// media request fails, so check before asking it to play.
  Future<void> _reviveServer() async {
    if (_loopback.port == null) return;
    final before = _origin;
    await _loopback.revive();
    if (_disposed || _loopback.port == null || _origin == before) return;
    if (_headless != null) await _restartWebView();
  }

  @visibleForTesting
  static bool isOwnRequest(HttpHeaders headers, int port) =>
      EmeLoopbackServer.isOwnRequest(headers, port);

  @visibleForTesting
  static bool isAllowedProvisionTarget(String raw) =>
      EmeLoopbackServer.isAllowedProvisionTarget(raw);

  static Future<Uint8List> consolidatedBody(HttpRequest request) =>
      EmeLoopbackServer.consolidatedBody(request);

  /// Plays an encrypted track downloaded via the protocol.
  /// [m4a] is the encrypted fMP4; [m3u8] the raw sneaktables policy=1
  /// playlist (with EXT-X-KEY/MAP/BYTERANGE);
  /// [licensePoster] forwards the license to Spotify from Dart;
  /// [certFetcher] fetches the application certificate.
  /// When [fairPlay] is true (macOS / iOS, see useFairPlay in fairplay.dart),
  /// the playlist's KEY line is rewritten to skd:// +
  /// com.apple.streamingkeydelivery, and the page starts EME with keySystem
  /// `com.apple.fps`; licensePoster/certFetcher must then use the
  /// fairplay-license endpoints.
  /// [fairPlayFileId] is the FairPlay FPS content ID (= the track's file_id,
  /// see fairplay.dart).
  Future<void> play({
    required File m4a,
    required String m3u8,
    required Future<Uint8List> Function(Uint8List request) licensePoster,
    required Future<Uint8List> Function() certFetcher,
    bool fairPlay = false,
    String? fairPlayFileId,
    bool autoplay = true,
    Duration? initialPosition,
  }) async {
    // Start a new generation first (synchronously, before any await): from
    // here on, late proxy failures / page errors from the previous track are
    // all dropped as leftovers
    _beginGeneration();
    final gen = _playGen;
    _intentRevision++;
    _wantsPlay = autoplay;
    await _ensureServer();
    if (Platform.isIOS) await _reviveServer();
    if (_disposed || gen != _playGen) return;
    _licensePoster = licensePoster;
    _certFetcher = certFetcher;
    _audioFile = m4a;
    _fairPlayMode = fairPlay;
    if (_rebindBeforePlay) {
      debugPrint('[ios-hls] 未收到播放清单请求，重建本机服务与播放页');
      await _loopback.rebind();
      if (_disposed || gen != _playGen) return;
      _rebindBeforePlay = false;
      _webViewStalled = true;
    }
    if (_webViewStalled || _rebuildAfterThrottle) {
      final why = _webViewStalled ? '页面上次未响应' : '限流一直没解除';
      debugPrint('[eme] $why，重建 WebView/Chrome 页面');
      _webViewStalled = false;
      _rebuildAfterThrottle = false;
      await _restartWebView();
    }
    try {
      await _ensurePageReady();
    } on _PlayerPageLoadError catch (error) {
      if (!Platform.isIOS || !error.connectionFailed) rethrow;
      if (_disposed || gen != _playGen) return;
      // Retry the local page once, before starting any media requests.
      // Rebuilding the WebView alone would reuse the same failed listener.
      debugPrint('[eme] 本机播放页连接失败（${error.type}），重新绑定并重试');
      await _loopback.rebind();
      if (_disposed || gen != _playGen) return;
      await _restartWebView();
      await _ensurePageReady();
      _webViewStalled = false;
    }
    if (_disposed || gen != _playGen) return;
    // A fresh listener has a new port. Build the playlist only after the
    // page and its origin have settled.
    _localM3u8 = _localizeM3u8(
      m3u8,
      fairPlay: fairPlay,
      fileIdHex: fairPlayFileId,
    );

    // FairPlay uses WebKit's native HLS + legacy EME (webkitneedkey), not
    // hls.js/MSE: on the MSE path the system requests keys by sample KID, and
    // the SPC's content ID becomes the KID too, but Spotify only accepts the
    // bare file_id (always 500). Native HLS key requests match samples by the
    // playlist's skd:// URI, and the page fills in the content ID itself, so
    // both ends line up.
    for (var attempt = 0; ; attempt++) {
      final options =
          '$_wantsPlay, $_intentRevision, ${(initialPosition?.inMilliseconds ?? 0) / 1000}';
      final fn = fairPlay
          ? 'emePlayNativeFps($gen, ${jsonEncode(fairPlayFileId)}, $options)'
          : 'emePlayHls(false, $gen, $options)';
      // Volume first: the new audio element picks up the volume the page
      // remembered, so it doesn't start at the default 100%
      final equalizer = _equalizer == null ? '' : '${_equalizerCall()}; ';
      final v =
          await _callAsync(
            'emeSetVolume($_volume); ${equalizer}return await $fn;',
          ).timeout(
            pageReadyTimeout,
            onTimeout: () {
              _webViewStalled = true;
              throw const EmePlaybackException('全曲播放启动超时（页面 JS 未响应）');
            },
          );
      if (_disposed || gen != _playGen) return;
      debugPrint('[eme] 播放页启动 gen=$gen 结果: $v');
      if (v is! String || !v.startsWith('ERR:')) return;
      final noFairPlay = v.startsWith('ERR:NOFPS:');
      if (noFairPlay && Platform.isIOS && _hasPlayedOnIos) {
        // A replacement WKWebView can report a different capability from
        // the page that just played. Recheck in one fresh page, before any
        // media requests. Keep both the generation and latest pause intent.
        _webViewStalled = true;
        if (attempt == 0) {
          debugPrint('[ios-hls] 新播放页能力与上次播放不一致，重建一次');
          await _restartWebView();
          if (_disposed || gen != _playGen) return;
          await _ensurePageReady();
          if (_disposed || gen != _playGen) return;
          _webViewStalled = false;
          continue;
        }
      }
      if (noFairPlay) _fairPlayUnavailable = true;
      throw EmePlaybackException(
        'EME 播放启动失败：$v',
        isWidevineMissing: noFairPlay,
      );
    }
  }

  /// Localizes Spotify's HLS playlist: the MAP and segment URLs all point to
  /// the local m4a (keeping BYTERANGE), and EXT-X-KEY (the PSSH data URI) is
  /// kept as is, since HLS.js uses it as the EME initData.
  /// When [widevineKeyFormat] is true, KEYFORMAT is rewritten to the Widevine
  /// UUID form: ExoPlayer only recognizes KEYFORMAT by UUID; this only
  /// affects the playlist fed to the native player, not the WebView/hls.js
  /// path.
  /// When [fairPlay] is true, the KEY line is rewritten entirely into the
  /// FairPlay form (skd:// + file_id +
  /// KEYFORMAT=com.apple.streamingkeydelivery), with file_id passed in via
  /// [fileIdHex].
  String _localizeM3u8(
    String m3u8, {
    bool widevineKeyFormat = false,
    bool fairPlay = false,
    String? fileIdHex,
  }) {
    if (RustCore.ready) {
      try {
        return rust.rustLocalizeHlsManifest(
          m3U8: m3u8,
          origin: _origin,
          widevineKeyFormat: widevineKeyFormat,
          fairPlay: fairPlay,
          fileIdHex: fileIdHex,
        );
      } catch (_) {}
    }
    final local = '$_origin/audio/current.m4a';
    final out = <String>[];
    for (final line in m3u8.split('\n')) {
      if (line.startsWith('#EXT-X-MAP:')) {
        // Replace URI="..." with the local one, keeping BYTERANGE
        out.add(line.replaceAll(RegExp(r'URI="[^"]*"'), 'URI="$local"'));
      } else if (line.startsWith('#EXT-X-KEY:') && fairPlay) {
        if (fileIdHex == null || fileIdHex.isEmpty) {
          throw StateError('FairPlay 清单生成失败：缺 file_id（FPS content ID）');
        }
        out.add(fairPlayKeyLine(fileIdHex));
      } else if (line.startsWith('#EXT-X-KEY:') && widevineKeyFormat) {
        out.add(_withWidevineKeyFormat(line));
      } else if (line.startsWith('http')) {
        out.add(local);
      } else {
        out.add(line);
      }
    }
    return out.join('\n');
  }

  /// The Widevine KEYFORMAT UUID (ExoPlayer uses it to parse the EXT-X-KEY
  /// data URI as a PSSH).
  static const _widevineKeyFormatUuid =
      'urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed';

  /// Rewrites/adds the Widevine UUID as the EXT-X-KEY line's KEYFORMAT;
  /// returns the line unchanged if it already has that value.
  static String _withWidevineKeyFormat(String line) {
    if (line.contains('KEYFORMAT="$_widevineKeyFormatUuid"')) return line;
    if (line.contains('KEYFORMAT="')) {
      return line.replaceAll(
        RegExp(r'KEYFORMAT="[^"]*"'),
        'KEYFORMAT="$_widevineKeyFormatUuid"',
      );
    }
    return '$line,KEYFORMAT="$_widevineKeyFormatUuid"';
  }

  /// Host entry point for the Android native DRM engine: only starts the
  /// local loopback server (**no WebView**), rewrites the playlist's
  /// KEYFORMAT to the Widevine UUID as ExoPlayer requires, and returns the
  /// URL to feed the native player.
  /// The downloaded encrypted m4a, the license/certificate proxy and the
  /// streaming range waits all reuse this class's existing implementation.
  Future<({String hlsUrl, String licenseUrl, String provisionUrl})>
  serveHlsForNative({
    required File m4a,
    required String m3u8,
    required Future<Uint8List> Function(Uint8List request) licensePoster,
    required Future<Uint8List> Function() certFetcher,
  }) async {
    _beginGeneration();
    await _ensureServer();
    _licensePoster = licensePoster;
    _certFetcher = certFetcher;
    _audioFile = m4a;
    _localM3u8 = _localizeM3u8(m3u8, widevineKeyFormat: true);
    return (
      hlsUrl: '$_origin/audio.m3u8',
      licenseUrl: '$_origin/license',
      provisionUrl: '$_origin/provision',
    );
  }

  Future<void> pause() {
    _wantsPlay = false;
    return _js('emePause($_playGen, ${++_intentRevision})');
  }

  Future<void> resume() {
    _wantsPlay = true;
    final intent = 'emeResume($_playGen, ${++_intentRevision})';
    if (!Platform.isIOS) return _js(intent);
    // The revision is already taken: a pause that comes in meanwhile wins
    return _reviveServer().then((_) => _js(intent));
  }

  Future<void> stop() {
    _beginGeneration();
    _wantsPlay = false;
    return _js('emeStop($_playGen, ${++_intentRevision})');
  }

  Future<void> seek(Duration pos) =>
      _js('emeSeek(${(pos.inMilliseconds / 1000).toStringAsFixed(3)})');
  Future<void> syncPosition() async {
    if (!Platform.isIOS) return _js('emeSyncPosition($_playGen)');
    // iOS can suspend the progress probe even while audio is playing.
    // A late read must never disable controls or invalidate the whole page.
    final controller = _controller;
    if (_syncingPosition ||
        controller == null ||
        _disposed ||
        !_pageReady.isCompleted) {
      return;
    }
    _syncingPosition = true;
    try {
      await controller
          .evaluateJavascript(source: 'emeSyncPosition($_playGen)')
          .timeout(controlTimeout);
    } catch (_) {
      // The next timeupdate or foreground poll will refresh the position.
    } finally {
      _syncingPosition = false;
    }
  }

  Future<void> setVolume(double v) {
    _volume = v.clamp(0.0, 1.0);
    return _js('emeSetVolume($_volume)');
  }

  EqualizerCurve? _equalizer;

  /// Also sent along with every song, because the page may have been rebuilt.
  Future<void> setEqualizer(EqualizerCurve? curve) async {
    _equalizer = curve;
    // Without a page there is nothing to change yet, and waiting for one could
    // take until the first song
    if (_controller == null && _chromePage == null) return;
    await _js(_equalizerCall());
  }

  String _equalizerCall() => 'emeSetEqualizer(${jsonEncode(_equalizer)})';

  /// Name of the local output device (the system's friendly device name,
  /// matching libmpv's device description); empty string = system default.
  /// Shared by all EME pages in the process, and resent automatically after
  /// a page rebuild.
  static String _outputLabel = '';
  static final Set<EmePlayer> _live = {};

  static Future<void> setOutputDeviceLabel(String label) async {
    _outputLabel = label;
    await Future.wait(_live.map((p) => p._applyOutputLabel()));
  }

  Future<void> _applyOutputLabel() =>
      _js('emeSetSink(${jsonEncode(_outputLabel)})');

  /// WebView2: Chromium only lists output devices and allows setSinkId when
  /// the origin has microphone permission.
  /// The local patch sets the permission state directly (without opening any
  /// capture device), and only for the local loopback origin.
  Future<void> _allowOutputSelection(InAppWebViewController controller) async {
    if (!Platform.isWindows) return;
    try {
      final id = controller.getViewId();
      final ok =
          await MethodChannel(
            'com.pichillilorenzo/flutter_inappwebview_$id',
          ).invokeMethod<bool>('flutifyAllowAudioOutputSelection', {
            'origin': _origin,
          });
      if (ok != true) debugPrint('[eme] 输出设备选择权限设置失败');
    } catch (e) {
      debugPrint('[eme] 输出设备选择权限设置异常：$e');
    }
  }

  /// Runs a piece of JS that returns a promise and gets its resolved value
  /// (WebView on Windows/macOS, Chrome on Linux).
  Future<String?> _callAsync(String body) async {
    final chrome = _chromePage;
    if (chrome != null) return chrome.callAsync(body);
    final c = await _readyController();
    final res = await c.callAsyncJavaScript(functionBody: body);
    final v = res?.value;
    return v is String ? v : v?.toString();
  }

  Future<void> _js(String source) async {
    // Linux: Chrome page (CDP).
    final chrome = _chromePage;
    if (chrome != null) {
      if (_webViewStalled) return;
      try {
        await _pageReady.future.timeout(pageReadyTimeout);
        await chrome.evaluate(source).timeout(controlTimeout);
      } on TimeoutException {
        _webViewStalled = true;
        debugPrint('[eme] Chrome 页面未响应（$source 超时），下次播放时重建');
      } catch (_) {}
      return;
    }
    final c = _controller;
    final generation = _playGen;
    // The page has been judged stuck: drop control commands (they can't run
    // anyway); the next play rebuilds the WebView
    if (c == null || _webViewStalled) return;
    try {
      // Evaluating before the page script is ready hits a ReferenceError
      // (e.g. emeSetVolume isn't defined yet when the startup volume is sent);
      // wait for the page to load first. If loading fails, _pageReady
      // completes with an error, which is caught and dropped here, so there's
      // no deadlock.
      await _pageReady.future.timeout(pageReadyTimeout);
      await c.evaluateJavascript(source: source).timeout(controlTimeout);
    } on TimeoutException {
      if (!identical(c, _controller) || generation != _playGen) return;
      if (Platform.isIOS &&
          (source.startsWith('emeSetVolume(') ||
              source.startsWith('emeSetSink('))) {
        return;
      }
      // A track change awaits a pause first: when the page is stuck we can
      // only let it through on timeout, otherwise even podcasts / local files
      // couldn't play
      _webViewStalled = true;
      debugPrint('[eme] 页面未响应（$source 超时），下次播放时重建 WebView');
    } catch (_) {}
  }

  /// Entry point for page events (for tests).
  @visibleForTesting
  void handleJsEvent(List<dynamic> args) => _onJsEvent(args);

  void _onJsEvent(List<dynamic> args) {
    final raw = args.isEmpty ? null : args.first;
    if (raw is! String) return;
    if (_disposed) return;
    final Map<String, dynamic> ev = jsonDecode(raw);
    // The page tags events with a generation per track instance (passed in by
    // emePlayHls); one that doesn't match the current generation is a
    // leftover from the previous track: only log it, don't advance the state
    // (otherwise an error from the old hls / old stall timer would mark the
    // new track as failed)
    final gen = ev['gen'];
    if (gen is num && gen.toInt() != _playGen && ev['type'] != 'log') {
      debugPrint(
        '[eme] 忽略上一首残留事件 ${ev['type']}（gen=$gen，当前 $_playGen）: ${ev['msg'] ?? ''}',
      );
      return;
    }
    switch (ev['type']) {
      case 'mediaControl':
        if (gen != _playGen || _playGen == 0) return;
        if (ev['action'] == 'nexttrack' || ev['action'] == 'previoustrack') {
          debugPrint('[ios-controls] ${ev['action']} gen=$_playGen');
        }
        final button = switch (ev['action']) {
          'previoustrack' => MediaButton.previous,
          'nexttrack' => MediaButton.next,
          'play' => MediaButton.play,
          'pause' => MediaButton.pause,
          _ => null,
        };
        if (button != null) {
          _mediaControls.add(MediaButtonEvent(button));
        } else if (ev['action'] == 'seekto') {
          final seconds = ev['seconds'];
          if (seconds is! num || !seconds.isFinite || seconds < 0) return;
          final position = Duration(milliseconds: (seconds * 1000).round());
          _mediaControls.add(MediaSeekEvent(position));
        }
      case 'position':
        _position = Duration(
          milliseconds: ((ev['position'] ?? 0) * 1000).round(),
        );
        final dur = (ev['duration'] ?? 0) * 1000;
        if (dur > 0) {
          final d = Duration(milliseconds: dur.round());
          if (d != _duration) {
            _duration = d;
            _durationController.add(d);
          }
        }
        _positionController.add(_position);
      case 'playing':
        if (Platform.isIOS && _fairPlayMode) {
          _hasPlayedOnIos = true;
          _fairPlayUnavailable = false;
        }
        _throttledInARow = 0;
        _interruption?.cancel();
        _interruption = null;
        _stateController.add(EmePlayerState.playing);
      case 'interrupted':
        _onInterrupted(ev);
      case 'buffering':
        _stateController.add(EmePlayerState.buffering);
      case 'ended':
        _stateController.add(EmePlayerState.ended);
      case 'error':
        final msg = (ev['msg'] ?? 'unknown').toString();
        debugPrint('[eme] 播放错误: $msg');
        // The proxy failure already recorded a more specific cause (license /
        // certificate); keep the first one
        if (lastError == null &&
            gen == _playGen &&
            _fairPlayMode &&
            _loopback.failedBeforePlaylist(msg)) {
          _rebindBeforePlay = true;
          lastError = LocalPlaylistException(msg);
        }
        lastError ??= _classifyError(msg);
        _stateController.add(EmePlayerState.error);
      case 'widevineUnavailable':
        _widevineUnavailable = true;
        if (!useFairPlay) {
          debugPrint('[eme] Widevine 不可用（后续播放错误按缺 Widevine 归类）: ${ev['msg']}');
        }
      case 'fairplayUnavailable':
        _fairPlayUnavailable = true;
        if (useFairPlay) {
          debugPrint('[eme] FairPlay 不可用（后续播放错误按缺 FairPlay 归类）: ${ev['msg']}');
        }
      case 'log':
        debugPrint('[eme-js] ${ev['msg']}');
    }
  }

  /// iOS: whether a song that the system stopped may play on by itself. Set at
  /// startup, asks the native side (`PlaybackInterruption` in
  /// AppDelegate.swift). Null: never.
  Future<bool> Function()? mayPlayOn;

  /// How long the system gets to let the song play on before it is reported as
  /// paused.
  @visibleForTesting
  static Duration interruptionGrace = const Duration(milliseconds: 800);
  Timer? _interruption;

  /// Playing on once has to do: if the system stops the song again right away,
  /// it means it.
  static const Duration playOnPause = Duration(seconds: 10);
  final Stopwatch _sincePlayOn = Stopwatch();

  /// The song stopped, but not because the listener paused it. Report that, so
  /// that the next tap on play plays, instead of pausing what is already
  /// silent.
  void _onInterrupted(Map<String, dynamic> ev) {
    if (!_wantsPlay) return;
    final seconds = ev['position'];
    debugPrint(
      '[ios-play] 系统停下了播放 原因=${ev['why']} '
      't=${seconds is num ? seconds.toStringAsFixed(1) : '?'} '
      '页面=${ev['visible']} gen=$_playGen',
    );
    _interruption?.cancel();
    if (ev['why'] != 'paused') {
      _interruption = null;
      _stateController.add(EmePlayerState.paused);
      return;
    }
    final gen = _playGen;
    final revision = _intentRevision;
    _interruption = Timer(interruptionGrace, () async {
      bool current() =>
          !_disposed && gen == _playGen && revision == _intentRevision;
      if (!current()) return;
      var playOn = false;
      if (!_sincePlayOn.isRunning || _sincePlayOn.elapsed > playOnPause) {
        try {
          playOn = await mayPlayOn?.call() ?? false;
        } catch (_) {}
      }
      // It may have played on, or the listener may have pressed something
      if (!current() || _interruption == null) return;
      _interruption = null;
      if (playOn) {
        _sincePlayOn
          ..reset()
          ..start();
        debugPrint('[ios-play] 回到主屏幕时被停下，接着放 gen=$gen');
        // Turned down again, the page reports it and this ends as paused
        await _js('emeRecover($gen)');
      } else {
        _stateController.add(EmePlayerState.paused);
      }
    });
  }

  /// Classifies by HLS.js details / error text: flags clear DRM/CDM absence
  /// (retrying is pointless); a page media error doesn't prove the web login
  /// has expired, and token / license errors are classified by the proxy by
  /// type.
  /// In [_fairPlayMode], decides by FairPlay (lacking Widevine is expected on
  /// macOS, so it can't be used as evidence).
  EmePlaybackException _classifyError(String msg) {
    if (_fairPlayMode) {
      final noFps =
          _fairPlayUnavailable ||
          msg.toLowerCase().contains('keysystemnoaccess');
      return EmePlaybackException(
        'FairPlay/EME：$msg',
        isWidevineMissing: noFps,
      );
    }
    final noWidevine =
        _widevineUnavailable || msg.toLowerCase().contains('keysystemnoaccess');
    return EmePlaybackException(msg, isWidevineMissing: noWidevine);
  }

  Future<void> dispose() async {
    _live.remove(this);
    if (_disposed) return;
    _disposed = true;
    _interruption?.cancel();
    unawaited(_mediaControls.close());
    await stop();
    await _headless?.dispose();
    _headless = null;
    _controller = null;
    await _chromeSub?.cancel();
    _chromeSub = null;
    _chromePage = null;
    await _loopback.close();
    _httpClient.close();
  }
}

enum EmePlayerState { playing, paused, buffering, ended, error }

class _PlayerPageLoadError extends StateError {
  _PlayerPageLoadError(this.type, String description)
    : super('EME 页加载失败（$type）：$description');

  final WebResourceErrorType type;

  bool get connectionFailed =>
      type == WebResourceErrorType.CANNOT_CONNECT_TO_HOST ||
      type == WebResourceErrorType.HOST_LOOKUP ||
      type == WebResourceErrorType.NETWORK_CONNECTION_LOST ||
      type ==
          WebResourceErrorType
              .APP_TRANSPORT_SECURITY_REQUIRES_SECURE_CONNECTION;
}

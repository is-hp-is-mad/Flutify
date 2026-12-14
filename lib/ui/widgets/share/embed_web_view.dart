import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/l10n.dart';
import '../../../models/share_target.dart';
import '../../../services/auth/auth_constants.dart';
import '../../../services/eme/eme_player.dart';
import '../app_button.dart';
import '../flutify_progress.dart';
import '../route_settled.dart';

/// Loads the official embed page in the system WebView. When unavailable,
/// says so clearly; the iframe code can still be copied.
class EmbedWebView extends StatefulWidget {
  final ShareTarget target;
  final EmbedSize size;
  final bool dark;

  const EmbedWebView({
    super.key,
    required this.target,
    required this.size,
    required this.dark,
  });

  static bool enabled =
      !kIsWeb &&
      (Platform.isWindows ||
          Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isMacOS) &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  /// Settings for the embed page WebView. Android defaults to hybrid
  /// composition: while the WebView is on screen, the whole Flutter frame is
  /// composited on the main thread, and the share sheet's background blur,
  /// dragging and scrolling all slow down every frame, so it renders into a
  /// texture instead and is composited with the rest of the UI.
  static InAppWebViewSettings settings() => InAppWebViewSettings(
    transparentBackground: true,
    disableContextMenu: true,
    supportZoom: false,
    useShouldOverrideUrlLoading: true,
    mediaPlaybackRequiresUserGesture: true,
    userAgent: SpotifyAuthConstants.webUserAgent,
    useHybridComposition: false,
  );

  @override
  State<EmbedWebView> createState() => _EmbedWebViewState();
}

class _EmbedWebViewState extends State<EmbedWebView> {
  bool _ready = false;
  bool _loaded = false;
  bool _failed = false;
  bool _unavailable = false;
  int _attempt = 0;
  Timer? _timeout;

  String get _url => widget.target.embedUrl(dark: widget.dark);

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    final attempt = ++_attempt;
    try {
      if (!EmbedWebView.enabled ||
          (Platform.isWindows &&
              await WebViewEnvironment.getAvailableVersion() == null)) {
        if (mounted) setState(() => _unavailable = true);
        return;
      }
      // Sharing can open before the player: wait for the shared environment
      // so it does not fight the default environment for the data directory.
      await EmePlayer.ensureEnvironment();
      if (!mounted || attempt != _attempt) return;
      setState(() => _ready = true);
      _timeout = Timer(const Duration(seconds: 25), () => _fail(attempt));
    } catch (_) {
      _fail(attempt);
    }
  }

  void _fail(int attempt) {
    if (!mounted || attempt != _attempt) return;
    _timeout?.cancel();
    setState(() => _failed = true);
  }

  void _retry() {
    _timeout?.cancel();
    setState(() {
      _ready = false;
      _loaded = false;
      _failed = false;
      _unavailable = false;
    });
    unawaited(_prepare());
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  bool _isEmbedPage(WebUri? uri) =>
      uri == null ||
      uri.scheme == 'about' ||
      (uri.host == 'open.spotify.com' && uri.path.startsWith('/embed/'));

  void _openExternally(WebUri? uri) {
    if (uri == null || !['https', 'http', 'spotify'].contains(uri.scheme)) {
      return;
    }
    unawaited(
      launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      ).catchError((_) => false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final attempt = _attempt;
    return SizedBox(
      height: widget.size.height.toDouble(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: _failed || _unavailable
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainer,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _unavailable
                                ? l10n.shareEmbedUnavailable
                                : l10n.shareEmbedFailed,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        AppButton.text(
                          onPressed: _retry,
                          child: Text(l10n.commonRetry),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  if (_ready)
                    // Add the WebView only after the share sheet settles and
                    // remove it before closing, so sliding does not drop
                    // frames
                    RouteSettled(
                      child: InAppWebView(
                        key: ValueKey(attempt),
                        webViewEnvironment: EmePlayer.cachedEnvironment,
                        initialUrlRequest: URLRequest(url: WebUri(_url)),
                        initialSettings: EmbedWebView.settings(),
                        onLoadStop: (_, _) {
                          if (!mounted || attempt != _attempt) return;
                          _timeout?.cancel();
                          setState(() => _loaded = true);
                        },
                        onReceivedError: (_, request, _) {
                          if (request.isForMainFrame ?? true) _fail(attempt);
                        },
                        onReceivedHttpError: (_, request, response) {
                          if ((request.isForMainFrame ?? true) &&
                              (response.statusCode ?? 0) >= 400) {
                            _fail(attempt);
                          }
                        },
                        shouldOverrideUrlLoading: (_, action) async {
                          if (action.isForMainFrame == false ||
                              _isEmbedPage(action.request.url)) {
                            return NavigationActionPolicy.ALLOW;
                          }
                          _openExternally(action.request.url);
                          return NavigationActionPolicy.CANCEL;
                        },
                        onCreateWindow: (_, action) async {
                          _openExternally(action.request.url);
                          return false;
                        },
                      ),
                    ),
                  // Keep the WebView drawing; the loading bar only covers the
                  // top.
                  if (!_loaded)
                    const Align(
                      alignment: Alignment.topCenter,
                      child: FlutifyLinearProgress(),
                    ),
                ],
              ),
      ),
    );
  }
}

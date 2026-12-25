import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'orientation_policy.dart';

/// System UI setup at startup: edge-to-edge content and the phone portrait
/// lock.
///
/// On Android these two messages are handled by the PlatformPlugin on the
/// activity. audio_service makes the activity and the background media
/// service share one engine: when the system (HyperOS control center,
/// Bluetooth / car head unit, home-screen widgets, etc.) binds the media
/// service, Dart `main` is run in the background first, before any activity
/// exists; Flutter's PlatformChannel then drops the message without replying,
/// the `await` never completes, and startup hangs at "Preparing runtime".
/// When the app is opened later, the activity attaches to the same cached
/// engine and main does not re-run, so all that's left is waiting for the
/// watchdog to time out.
///
/// So every call here has a time limit and stops blocking startup if no reply
/// comes; it is set again when the UI actually returns to the foreground
/// (resumed), with a few backoff retries in the background as well. After
/// that it is reapplied on every return to the foreground: both settings are
/// reset when the cached engine gets a new activity.
class SystemUiSetup {
  SystemUiSetup({
    Future<void> Function()? enableEdgeToEdge,
    Future<bool> Function()? applyOrientation,
    this.callTimeout = const Duration(seconds: 3),
    this.retryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ],
    void Function(String message)? log,
    bool? mobile,
  }) : _enableEdgeToEdge = enableEdgeToEdge ?? _BarsMode().apply,
       _mobile = mobile ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS)),
       _applyOrientation = applyOrientation ?? OrientationPolicy.apply,
       _log = log ?? debugPrint;

  /// The instance used by the app.
  static SystemUiSetup get instance => _instance;
  static SystemUiSetup _instance = SystemUiSetup();

  @visibleForTesting
  static set instance(SystemUiSetup value) => _instance = value;

  final Future<void> Function() _enableEdgeToEdge;
  final Future<bool> Function() _applyOrientation;
  final bool _mobile;
  final void Function(String message) _log;

  /// How long to wait for a single platform message at most. With an activity
  /// it normally returns within a few milliseconds.
  final Duration callTimeout;

  /// Intervals for background retries when the first attempt did not stick
  /// (waited in turn; once used up, only returning to the foreground sets it
  /// again).
  final List<Duration> retryDelays;

  bool _applied = false;
  int _attempt = 0;
  Future<bool>? _running;
  Timer? _retryTimer;
  int _retryIndex = 0;
  AppLifecycleListener? _lifecycle;

  /// Both settings are confirmed applied.
  bool get applied => _applied;

  /// Called at startup: waits at most [callTimeout] and returns whether both
  /// are applied. Does not throw if not; background retries and the
  /// return-to-foreground reapply take over.
  Future<bool> apply() async {
    _listenForResume();
    final ok = await _attemptOnce('startup');
    if (!ok) _scheduleRetry();
    return ok;
  }

  /// Turns the phone to landscape with the system bars hidden ([on]), or back
  /// to the normal state. Survives leaving and reopening the app.
  Future<void> setLandscape(bool on) async {
    if (!_mobile) return;
    OrientationPolicy.setLandscape(on);
    await _running;
    await _attemptOnce(on ? 'landscape' : 'landscape off');
  }

  Future<bool> _attemptOnce(String reason) {
    final running = _running;
    if (running != null) return running;
    final future = _run(reason).whenComplete(() => _running = null);
    _running = future;
    return future;
  }

  Future<bool> _run(String reason) async {
    final attempt = ++_attempt;
    final watch = Stopwatch()..start();
    final results = await Future.wait([
      _timed(_enableEdgeToEdge().then((_) => true)),
      _timed(_applyOrientation()),
    ]);
    final edgeToEdge = results[0];
    final orientation = results[1];
    final ok = edgeToEdge != false && orientation != false;
    _log(
      '[Startup] System UI attempt $attempt ($reason): '
      'edge-to-edge ${_describe(edgeToEdge)}, '
      'orientation ${_describe(orientation)}, '
      '${watch.elapsedMilliseconds}ms',
    );
    if (ok) {
      _applied = true;
      _retryTimer?.cancel();
      _retryTimer = null;
    }
    return ok;
  }

  /// `true` on success, `false` on failure or when it cannot be done yet (e.g.
  /// no UI size yet), `null` on timeout with no reply.
  Future<bool?> _timed(Future<bool> call) => call
      .then<bool?>((value) => value)
      .timeout(callTimeout, onTimeout: () => null)
      .catchError((Object error) {
        _log('[Startup] System UI call failed: $error');
        return false;
      });

  static String _describe(bool? result) => switch (result) {
    true => 'ok',
    false => 'skipped',
    null => 'no reply',
  };

  void _scheduleRetry() {
    if (_applied || _retryTimer != null) return;
    if (_retryIndex >= retryDelays.length) return;
    final delay = retryDelays[_retryIndex++];
    _retryTimer = Timer(delay, () async {
      _retryTimer = null;
      final ok = await _attemptOnce('retry');
      if (!ok) _scheduleRetry();
    });
  }

  void _listenForResume() {
    if (_lifecycle != null) return;
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_attemptOnce('resume')),
    );
  }

  @visibleForTesting
  void dispose() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
  }
}

/// Hides the system bars while a page holds the screen in landscape, and
/// brings them back afterwards.
class _BarsMode {
  bool _hidden = false;

  Future<void> apply() async {
    if (OrientationPolicy.landscape) {
      _hidden = true;
      return SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    await Future.wait([
      // On Android, edge-to-edge only changes how the content is laid out and
      // leaves bars that immersive mode has hidden as they are: they have to
      // be shown first.
      if (_hidden)
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: SystemUiOverlay.values,
        ),
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
    ]);
    // Without an answer this stays set, for the next return to the foreground.
    if (!OrientationPolicy.landscape) _hidden = false;
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../auth/login_region_check.dart';

/// Network egress region gate before playback / loading.
///
/// Uses the same check as the login page ([LoginRegionCheck]): when the egress
/// is in mainland China, playback doesn't start, turning "why is this track
/// silent" into an understandable message. The check runs in a headless
/// WebView, so it only happens when playback is really about to start, and
/// the result is cached per network environment (see [markNetworkChanged]).
///
/// When the check is turned off (setting) or the user chose "skip for this
/// session", [ensureAllowed] lets everything through without a single check.
class PlaybackRegionGate {
  PlaybackRegionGate({
    this._probe,
    bool Function()? enabled,
    bool Function()? recheckOnNetworkChange,
    bool Function()? skipThisRun,
    this._environment,
  }) : _enabled = enabled ?? (() => true),
       _recheckOnNetworkChange = recheckOnNetworkChange ?? (() => true),
       _skipThisRun = skipThisRun ?? (() => LoginRegionCheck.skippedThisRun);

  /// Without an injected probe, reads the Cloudflare trace in a headless
  /// WebView using [_environment].
  final LoginRegionProbe? _probe;
  final bool Function() _enabled;
  final bool Function() _recheckOnNetworkChange;
  final bool Function() _skipThisRun;

  /// Notified when the network environment changes and "recheck on network
  /// change" is on (the player subscribes to recheck live during playback).
  VoidCallback? onNetworkChanged;

  /// Whether a playing player has attached a network change listener.
  bool get hasActivePlaybackListener => onNetworkChanged != null;

  /// Rechecks the egress live during playback: drops the verdict and notifies
  /// the player to re-verify immediately, interrupting at once if the egress
  /// switches back to mainland China mid-playback.
  void recheckLive() {
    if (!_enabled() || _skipThisRun() || !_recheckOnNetworkChange()) return;
    _known = null;
    _inFlight = null;
    onNetworkChanged?.call();
  }

  /// WebView2 environment shared with the login page (only one instance is
  /// allowed per user data directory).
  WebViewEnvironment? _environment;

  /// Fills in the environment when it wasn't ready yet. An environment instance
  /// may only be created once, so a late injection just replaces the null.
  void attachEnvironment(WebViewEnvironment? environment) {
    _environment ??= environment;
  }

  /// Each check runs only once: concurrent playback starts (prefetch / auto
  /// skip) shouldn't each open a headless WebView.
  Future<LoginRegion>? _inFlight;

  /// The known egress region; invalidated when the network environment or the
  /// setting changes.
  LoginRegion? _known;

  /// The currently known egress is mainland China.
  bool get isBlocked => _known?.isMainlandChina ?? false;

  /// The two-letter country / region code from the most recent check.
  String? get country => _known?.code;

  /// The network environment changed (the user changed proxy / switched
  /// networks): the next [ensureAllowed] checks again. Only called when the
  /// network really changed, with no periodic polling; with "recheck on
  /// network change" off, the previous result is kept.
  void markNetworkChanged() {
    if (!_recheckOnNetworkChange()) return;
    _known = null;
    _inFlight = null;
    onNetworkChanged?.call();
  }

  /// Clears the verdict when the setting changes: turning it off and on again
  /// should recheck rather than reuse the old result from before.
  void reset() {
    _known = null;
    _inFlight = null;
  }

  /// Call before playback / loading: returns null to allow, otherwise the
  /// reason for blocking.
  Future<PlaybackRegionBlock?> ensureAllowed() async {
    if (!_enabled() || _skipThisRun()) return null;
    final known = _known;
    if (known != null) {
      return known.isMainlandChina ? PlaybackRegionBlock(known.code) : null;
    }
    final probe =
        _probe ?? (() => LoginRegionCheck.detect(environment: _environment));
    final result = await (_inFlight ??= probe().whenComplete(() {
      _inFlight = null;
    }));
    _known = result;
    return result.isMainlandChina ? PlaybackRegionBlock(result.code) : null;
  }
}

/// Blocked by the region gate: the egress is in [code] (currently only `CN`
/// gets here).
@immutable
class PlaybackRegionBlock {
  const PlaybackRegionBlock(this.code);

  final String? code;
}

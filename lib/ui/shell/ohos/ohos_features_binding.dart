import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/ohos_feature_settings.dart';
import '../../../models/playback_session.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../providers/spotify_provider.dart';
import '../../../services/ohos/ohos_features.dart';
import '../../../services/super_screen/super_screen_controls.dart';
import '../../screens/player/super_screen_page.dart';
import '../../widgets/connect/connect_actions.dart';
import '../../widgets/toast/app_toast.dart';

/// Connects [OhosFeatures] to the settings, the lyrics, the playback session
/// and the super screen.
///
/// Sits below the root navigator. Returns [child] as it is when there is no
/// [OhosFeatures] (every platform but HarmonyOS).
class OhosFeaturesBinding extends StatefulWidget {
  const OhosFeaturesBinding({super.key, required this.child});

  final Widget child;

  @override
  State<OhosFeaturesBinding> createState() => _OhosFeaturesBindingState();
}

class _OhosFeaturesBindingState extends State<OhosFeaturesBinding> {
  OhosFeatures? _features;
  StreamSubscription<String>? _lyricsCached;
  PlaybackProvider? _playback;
  ConnectProvider? _connect;
  Timer? _sessionTimer;

  /// The super screen on show was opened by standing the phone up.
  bool _openedByStand = false;

  @override
  void initState() {
    super.initState();
    final features = context.read<OhosFeatures?>();
    _features = features;
    if (features == null) return;
    final spotify = context.read<SpotifyProvider>();
    features
      ..lyricsLoader = spotify.fetchLyrics
      ..lyricsSourceReady()
      ..onStand = _onStand
      ..onHandover = (() => unawaited(_takeHandover()))
      ..onHandedOver = _onHandedOver;
    _lyricsCached = spotify.lyricsCached.listen(features.lyricsCached);
    _playback = context.read<PlaybackProvider>()..addListener(_onPlayback);
    _connect = context.read<ConnectProvider?>()?..addListener(_onPlayback);
    _onPlayback();
    // Started by moving the app here from another device
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_takeHandover()),
    );
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    unawaited(_lyricsCached?.cancel());
    _playback?.removeListener(_onPlayback);
    _connect?.removeListener(_onPlayback);
    _features
      ?..lyricsLoader = null
      ..onStand = null
      ..onHandover = null
      ..onHandedOver = null;
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Stand
  // ---------------------------------------------------------------------------

  void _onStand(bool standing) {
    if (!mounted) return;
    if (!standing) {
      if (_openedByStand) context.read<SuperScreenControls?>()?.leave();
      return;
    }
    final playing = ConnectActions.isRemoteNow(context)
        ? context.read<ConnectProvider>().player.isAudible
        : context.read<PlaybackProvider>().isPlaybackActive;
    final controls = context.read<SuperScreenControls?>();
    if (!playing || controls == null || controls.active) return;
    unawaited(_openSuperScreen());
  }

  Future<void> _openSuperScreen() async {
    _openedByStand = true;
    try {
      // Nobody is there to read the note about the gestures; taking the phone
      // away closes the lyrics again
      await SuperScreenPage.open(context, guide: false);
    } finally {
      _openedByStand = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Continuing on another device
  // ---------------------------------------------------------------------------

  /// The system takes at most 100 KB; the text is UTF-16 on the way.
  static const _maxSessionLength = 40000;

  /// Playback notifies in bursts, and a session is not cheap to write out.
  void _onPlayback() => _sessionTimer ??= Timer(const Duration(seconds: 1), () {
    _sessionTimer = null;
    if (mounted) _features?.updateSession(_session());
  });

  String? _session() {
    // A Connect device plays: there is nothing here to move
    if (ConnectActions.isRemoteNow(context)) return null;
    final full = context.read<PlaybackProvider>().sessionSnapshot;
    if (full == null) return null;
    for (var tracks = 60; ; tracks ~/= 2) {
      final text = jsonEncode(
        full
            .trimmed(before: tracks ~/ 10, after: tracks, queued: tracks ~/ 2)
            // Added by the native side at the moment of moving
            .copyWith(position: Duration.zero)
            .toJson(),
      );
      if (text.length <= _maxSessionLength) return text;
      if (tracks == 0) return null;
    }
  }

  Future<void> _takeHandover() async {
    final handover = await _features?.takeHandover();
    if (handover == null || !mounted) return;
    PlaybackSession? session;
    try {
      session = PlaybackSession.fromJson(jsonDecode(handover.session));
    } on FormatException {
      return;
    }
    if (session == null) return;
    final signedIn = context.read<AuthProvider?>()?.isSignedIn ?? false;
    AppToast.show(
      context,
      context.l10n.ohosContinued(session.current.name),
      icon: Icons.devices_rounded,
    );
    await context.read<PlaybackProvider>().adoptSession(
      session.copyWith(position: handover.position),
      play: handover.playing && signedIn,
    );
  }

  void _onHandedOver() {
    if (mounted) unawaited(context.read<PlaybackProvider>().pause());
  }

  @override
  Widget build(BuildContext context) {
    final features = _features;
    if (features == null) return widget.child;
    final settings = context.select<PreferencesProvider, OhosFeatureSettings>(
      (p) => p.prefs.ohosFeatures,
    );
    // Turning a feature off notifies listeners, which must not happen while
    // this is building
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) features.configure(settings);
    });
    return widget.child;
  }
}

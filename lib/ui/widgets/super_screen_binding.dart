import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_preferences.dart';
import '../../providers/appearance_provider.dart';
import '../../providers/connect_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../providers/spotify_provider.dart';
import '../../services/super_screen/super_screen_channel.dart';
import '../../services/super_screen/super_screen_controls.dart';
import '../../theme/flutify_tokens.dart';
import 'connect/connect_actions.dart';

/// Connects the super screen to the settings, the app's language and accent,
/// and the lyrics shared with the rest of the app.
///
/// Placed in MaterialApp.builder. Returns [child] as it is where the super
/// screen isn't available (iOS, tests).
class SuperScreenBinding extends StatefulWidget {
  final Widget child;

  const SuperScreenBinding({super.key, required this.child});

  @override
  State<SuperScreenBinding> createState() => _SuperScreenBindingState();
}

class _SuperScreenBindingState extends State<SuperScreenBinding> {
  SuperScreenControls? _controls;
  StreamSubscription<String>? _lyricsCached;
  Timer? _positionTimer;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    final controls = context.read<SuperScreenControls?>();
    _controls = controls;
    if (controls == null) return;
    final spotify = context.read<SpotifyProvider>();
    final preferences = context.read<PreferencesProvider>();
    controls
      ..addListener(_onControls)
      ..onPlaybackCommand = _onPlaybackCommand
      ..lyricsLoader = spotify.fetchLyrics
      ..onDisplaysChosen = (ids) {
        final prefs = preferences.prefs;
        preferences.update(
          prefs.copyWith(
            superScreen: prefs.superScreen.copyWith(displays: ids),
          ),
        );
      };
    // The phone's displays are unknown while the app was only started in the
    // background to play.
    _lifecycle = AppLifecycleListener(onResume: controls.refreshDisplays);
    _lyricsCached = spotify.lyricsCached.listen(controls.lyricsCached);
  }

  /// While something shows the super screen, keep its clock exact.
  void _onControls() {
    if (_controls?.active ?? false) {
      _positionTimer ??= Timer.periodic(
        const Duration(seconds: 2),
        (_) => _syncPosition(),
      );
    } else {
      _positionTimer?.cancel();
      _positionTimer = null;
    }
  }

  /// Same as swiping the cover in the player: "previous" always means the
  /// track before, never the start of this one.
  void _onPlaybackCommand(SuperScreenCommand command) {
    final connect = context.read<ConnectProvider?>();
    if (connect != null && ConnectActions.isRemoteNow(context)) {
      unawaited(
        ConnectActions.run(
          context,
          () => switch (command) {
            SuperScreenCommand.toggle => connect.togglePlayPause(),
            SuperScreenCommand.next => connect.skipNext(),
            SuperScreenCommand.previous => connect.skipPrevious(),
            SuperScreenCommand.exit => Future.value(),
          },
        ),
      );
      return;
    }
    final playback = context.read<PlaybackProvider>();
    switch (command) {
      case SuperScreenCommand.toggle:
        unawaited(playback.togglePlayPause());
      case SuperScreenCommand.next:
        unawaited(playback.nextTrack());
      case SuperScreenCommand.previous:
        unawaited(playback.previousTrack(allowRestart: false));
      case SuperScreenCommand.exit:
    }
  }

  void _syncPosition() {
    final playback = context.read<PlaybackProvider>();
    final remote = ConnectActions.isRemoteNow(context);
    if (!remote && playback.isBuffering) return;
    _controls?.syncPosition(
      remote
          ? context.read<ConnectProvider>().position.value
          : playback.position,
    );
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    _lifecycle?.dispose();
    unawaited(_lyricsCached?.cancel());
    _controls
      ?..removeListener(_onControls)
      ..onPlaybackCommand = null
      ..lyricsLoader = null
      ..onDisplaysChosen = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controls = _controls;
    if (controls == null) return widget.child;
    final prefs = context.select<PreferencesProvider, AppPreferences>(
      (p) => p.prefs,
    );
    final appearance = context.read<AppearanceProvider>();
    context.select<AppearanceProvider, Color>((a) => a.accent);
    final accent = appearance
        .theme(Brightness.dark)
        .colorScheme
        .primary
        .toARGB32();
    final locale = Localizations.localeOf(context).toLanguageTag();
    final reduceMotion = context.reduceMotion;
    final powerSaving = context.tokens.powerSaving;
    // The super screen listens to the result, and nothing may rebuild while
    // this widget is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controls.configure(
        settings: powerSaving
            ? prefs.superScreen.copyWith(particles: LyricsParticles.off)
            : prefs.superScreen,
        shortcuts: prefs.shortcuts,
        karaoke: prefs.richLyricsEnabled && prefs.lyricsKaraoke,
        accent: accent,
        locale: locale,
        reduceMotion: reduceMotion,
      );
    });
    return widget.child;
  }
}

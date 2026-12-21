import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/debug_toggles.dart';
import '../../../../providers/appearance_provider.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../../services/audio/track_rhythm.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/apple_music_background.dart';
import '../../../widgets/liquid_artwork_background.dart';

/// The liquid background shared by every lyrics screen: flowing blurred
/// artwork + a dimming layer.
///
/// Full-screen lyrics, the full-screen player's lyrics view, the desktop
/// right-pane lyrics and immersive lyrics all use it, so they look the same.
/// Like the native Android background, it keeps flowing slowly while paused; it
/// stops only under "Reduce motion" or battery saver. The dimming layer follows
/// the app's dark / light mode (lighter dimming and a brighter background in
/// light mode), while foreground text is always white, as in Apple Music 7.0;
/// this holds even when the host page forces a dark theme.
///
/// While a track plays and "Background follows the beat" is on (settings,
/// on by default), the flow follows the music: each beat swells the
/// background, lights it up and swirls the covers ahead, and louder passages
/// keep it brighter and faster. The beats come from the
/// playing audio where it can be read (Android DRM tracks, Windows) and
/// otherwise from Spotify's beat analysis of the track, lined up with the
/// playback position. Paused, or with neither, it falls back to the plain
/// flow above. The artwork and queue views (reducedEffects) never follow the
/// beat.
class LyricsBackdrop extends StatefulWidget {
  final String imageUrl;
  final bool reducedEffects;

  const LyricsBackdrop({
    super.key,
    required this.imageUrl,
    this.reducedEffects = false,
  });

  @override
  State<LyricsBackdrop> createState() => _LyricsBackdropState();
}

class _LyricsBackdropState extends State<LyricsBackdrop> {
  /// Spotify track ids; local files and episodes have no beat analysis.
  static final RegExp _trackId = RegExp(r'^[0-9A-Za-z]{22}$');

  final TrackRhythmClock _clock = TrackRhythmClock();
  PlaybackProvider? _playback;
  SpotifyProvider? _spotify;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    _clock.onDemand = _loadRhythm;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Hosts without the app's providers (previews, tests): plain flow.
    PlaybackProvider? playback;
    try {
      playback = Provider.of<PlaybackProvider>(context, listen: false);
    } on ProviderNotFoundException {
      playback = null;
    }
    try {
      _spotify = Provider.of<SpotifyProvider>(context, listen: false);
    } on ProviderNotFoundException {
      _spotify = null;
    }
    if (!identical(playback, _playback)) {
      _listen(false);
      _playback = playback;
    }
  }

  @override
  void dispose() {
    _listen(false);
    super.dispose();
  }

  /// Follows the position while "Background follows the beat" is on, also
  /// while paused, so resuming keeps the track's analysis and a correct clock.
  void _listen(bool on) {
    final playback = _playback;
    if (on == _listening || playback == null) return;
    _listening = on;
    if (on) {
      playback.positionNotifier.addListener(_onPosition);
      _onPosition();
    } else {
      playback.positionNotifier.removeListener(_onPosition);
    }
  }

  void _onPosition() {
    final playback = _playback;
    if (playback == null) return;
    // Buffering or loading: the position stands still, and so do the beats.
    _clock.updatePosition(
      playback.position,
      playing: playback.isPlaying && !playback.isBuffering,
    );
  }

  void _loadRhythm() {
    final trackId = _clock.trackId;
    final spotify = _spotify;
    if (trackId == null || spotify == null) return;
    unawaited(
      spotify.trackRhythm(trackId).then((rhythm) {
        if (mounted) _clock.setRhythm(trackId, rhythm);
      }),
    );
  }

  /// Whether "Background follows the beat" applies to this view.
  bool _rhythmEnabled(BuildContext context) {
    if (widget.reducedEffects || _playback == null) return false;
    try {
      return context.select<PreferencesProvider, bool>(
        (p) => p.prefs.lyricsRhythmBackground,
      );
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = AppearanceProvider.brightnessOf(context) == Brightness.dark;
    final enabled = _rhythmEnabled(context);
    final rhythm =
        enabled && context.select<PlaybackProvider, bool>((p) => p.isPlaying);
    final id = enabled
        ? context.select<PlaybackProvider, String?>((p) => p.currentTrack?.id)
        : null;
    _clock.setTrack(id != null && _trackId.hasMatch(id) ? id : null);
    _listen(enabled);
    if (enabled) {
      // Rebuilds when playback starts, stops or stalls; the position itself
      // may not change at that moment, so hand the new state to the clock.
      context.select<PlaybackProvider, bool>(
        (p) => p.isPlaying && !p.isBuffering,
      );
      _onPosition();
    }
    final trackRhythm = enabled && _spotify != null ? _clock : null;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AppleMusicBackground(
        imageUrl: widget.imageUrl,
        reducedEffects: widget.reducedEffects,
        dark: dark,
        rhythm: rhythm,
        trackRhythm: trackRhythm,
      );
    }
    // Non-lyrics views (artwork / queue) show only the static blurred artwork,
    // matching reducedEffects on Android; flowing resumes when switching to
    // lyrics, which avoids constant repainting of the whole player on Windows.
    final animate =
        !context.reduceMotion &&
        !context.tokens.powerSaving &&
        !widget.reducedEffects &&
        !DebugToggles.of(context).isOff(DebugToggle.flowingBackground);
    // Same recipe as the native Android background: black base, same rotation /
    // saturation / dimming / blur
    return LiquidArtworkBackground(
      imageUrl: widget.imageUrl,
      animate: animate,
      dark: dark,
      rhythm: rhythm,
      trackRhythm: trackRhythm,
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/app_preferences.dart';
import '../../providers/preferences_provider.dart';
import '../../providers/spotify_provider.dart';
import '../../services/lyric_bridge/lyric_metadata_controls.dart';

/// Connects Bluetooth (car head unit) lyrics / Flyme status bar lyrics / live
/// lyrics to UI state:
/// - Lyrics source = SpotifyProvider (sharing cache and completion with in-app
///   lyrics and taskbar lyrics);
/// - On settings changes, syncs the switches, translations and manually added
///   devices.
/// Returns [child] unchanged when no [LyricMetadataControls] is injected
/// (non-Android, tests).
class LyricBridgeBinding extends StatefulWidget {
  final Widget child;

  const LyricBridgeBinding({super.key, required this.child});

  @override
  State<LyricBridgeBinding> createState() => _LyricBridgeBindingState();
}

class _LyricBridgeBindingState extends State<LyricBridgeBinding>
    with WidgetsBindingObserver {
  LyricMetadataControls? _controls;
  StreamSubscription<String>? _lyricsCached;

  @override
  void initState() {
    super.initState();
    final controls = context.read<LyricMetadataControls?>();
    _controls = controls;
    if (controls == null) return;
    WidgetsBinding.instance.addObserver(this);
    final spotify = context.read<SpotifyProvider>();
    controls
      ..lyricsLoader = spotify.fetchLyrics
      ..lyricsSourceReady();
    _lyricsCached = spotify.lyricsCached.listen(controls.lyricsCached);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_lyricsCached?.cancel());
    _controls?.lyricsLoader = null;
    super.dispose();
  }

  /// Live notifications may have been allowed or blocked in system settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_controls?.recheckLiveLyrics());
    }
  }

  @override
  Widget build(BuildContext context) {
    final controls = _controls;
    if (controls == null) return widget.child;
    final prefs = context.select<PreferencesProvider, AppPreferences>(
      (p) => p.prefs,
    );
    controls.configure(
      mode: prefs.bluetoothLyrics,
      withTranslation: prefs.bluetoothLyricsTranslation,
      extraDevices: prefs.bluetoothLyricsDevices,
      flymeStatusBar: prefs.flymeStatusBarLyrics,
      liveLyrics: prefs.platformFeatures.liveLyrics,
      liveLyricsChannelName: context.l10n.liveLyricsChannel,
      liveLyricsStyle: (
        transparent: prefs.platformFeatures.liveLyricsTransparent,
        progress: prefs.platformFeatures.liveLyricsProgress,
      ),
    );
    return widget.child;
  }
}

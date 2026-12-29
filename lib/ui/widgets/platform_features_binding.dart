import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/app_command.dart';
import '../../models/platform_features.dart';
import '../../providers/auth_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../services/platform_features/platform_feature_services.dart';
import '../../theme/back_gesture_transitions.dart';
import '../shell/desktop/desktop_window.dart';

/// Wires [PlatformFeatureServices] to the UI state: the switches in settings,
/// localized texts, the signed-in account, and what is being played.
///
/// Returns [child] unchanged where the platform has none of them (tests
/// included).
class PlatformFeaturesBinding extends StatefulWidget {
  final Widget child;

  const PlatformFeaturesBinding({super.key, required this.child});

  @override
  State<PlatformFeaturesBinding> createState() =>
      _PlatformFeaturesBindingState();
}

class _PlatformFeaturesBindingState extends State<PlatformFeaturesBinding>
    with WidgetsBindingObserver {
  PlatformFeatureServices? _services;
  PlaybackProvider? _playback;

  @override
  void initState() {
    super.initState();
    final services = context.read<PlatformFeatureServices?>();
    if (services == null || services.isEmpty) return;
    _services = services;
    WidgetsBinding.instance.addObserver(this);
    services.mpris
      ?..onRaise = (() => unawaited(DesktopWindow.bringToFront()))
      ..onQuit = (() => unawaited(DesktopWindow.quit()));
    if (services.iconMenu != null) {
      _playback = context.read<PlaybackProvider>()..addListener(_onPlayback);
      _onPlayback();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playback?.removeListener(_onPlayback);
    _services?.mpris
      ?..onRaise = null
      ..onQuit = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_services?.android?.load());
    _services?.iconMenu?.retry();
  }

  void _onPlayback() =>
      _services?.iconMenu?.onPlaybackContext(_playback!.playbackContext);

  @override
  Widget build(BuildContext context) {
    final services = _services;
    if (services == null) return widget.child;
    final features = context.select<PreferencesProvider, PlatformFeatures>(
      (p) => p.prefs.platformFeatures,
    );
    final l10n = context.l10n;
    BackGesturePreview.enabled = features.backPreview;
    unawaited(services.mpris?.setEnabled(features.mediaControls));
    services.iconMenu?.configure(
      enabled: features.iconMenu,
      account: context.select<AuthProvider, String?>(
        (a) => a.isSignedIn ? a.username : null,
      ),
      // A phone shows only four or five entries and opens the app for each of
      // them; next and previous have their place in the notification there
      commands: Platform.isAndroid || Platform.isIOS
          ? {
              AppCommand.resume: l10n.shortcutResume,
              AppCommand.search: l10n.shortcutSearch,
              AppCommand.likedSongs: l10n.likedSongs,
            }
          : {
              AppCommand.toggle: l10n.shortcutPlayPause,
              AppCommand.next: l10n.shortcutNext,
              AppCommand.previous: l10n.shortcutPrevious,
            },
      recentTitle: l10n.iconMenuRecent,
    );
    unawaited(
      services.menuBarPlayer?.configure(
        enabled: features.menuBarPlayer,
        play: l10n.mediaPlay,
        pause: l10n.mediaPause,
        next: l10n.shortcutNext,
        previous: l10n.shortcutPrevious,
        open: l10n.taskbarLyricsMenuOpen,
        idle: l10n.menuBarPlayerIdle,
      ),
    );
    return widget.child;
  }
}

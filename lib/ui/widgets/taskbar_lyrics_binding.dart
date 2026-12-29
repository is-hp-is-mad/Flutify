import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/app_preferences.dart';
import '../../providers/appearance_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../providers/spotify_provider.dart';
import '../../services/taskbar_lyrics/taskbar_lyrics_channel.dart';
import '../../services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import '../../theme/flutify_tokens.dart';
import '../shell/desktop/desktop_window.dart';

/// Wires taskbar lyrics to the UI state (placed in MaterialApp.builder since
/// it needs localized strings):
/// - The on/off switch, color and opacity from the `歌词 → 任务栏歌词`
///   settings; the word-by-word sweep follows the "rich lyrics" and "word-by-
///   word karaoke sweep" settings;
/// - When following the accent color, uses the dark / light variants of the
///   current theme accent (which changes with the cover's dominant color);
/// - Lyrics source = SpotifyProvider (shares the cache and LRCLIB completion
///   with in-app lyrics); lyrics fetched in the app are synced to the
///   taskbar;
/// - The context menu's `打开 Flutify` brings the window to the front, and
///   `关闭任务栏歌词` writes back to settings.
/// Returns [child] as is when no [TaskbarLyricsControls] is injected
/// (non-Windows, tests).
class TaskbarLyricsBinding extends StatefulWidget {
  final Widget child;

  const TaskbarLyricsBinding({super.key, required this.child});

  @override
  State<TaskbarLyricsBinding> createState() => _TaskbarLyricsBindingState();
}

class _TaskbarLyricsBindingState extends State<TaskbarLyricsBinding> {
  TaskbarLyricsControls? _controls;
  StreamSubscription<String>? _lyricsCached;

  // Recompute the two accent variants only when the accent changes (this
  // generates a whole theme)
  Color? _accent;
  (int, int) _accentTones = (0xFF1ED760, 0xFF1DB954);

  @override
  void initState() {
    super.initState();
    final controls = context.read<TaskbarLyricsControls?>();
    _controls = controls;
    if (controls == null) return;
    final spotify = context.read<SpotifyProvider>();
    final preferences = context.read<PreferencesProvider>();
    controls
      ..lyricsLoader = spotify.fetchLyrics
      ..lyricsReloader = spotify.refetchLyrics
      ..onOpen = () {
        unawaited(DesktopWindow.bringToFront());
      }
      ..onDisable = () {
        preferences.update(preferences.prefs.copyWith(taskbarLyrics: false));
      }
      ..lyricsSourceReady();
    _lyricsCached = spotify.lyricsCached.listen(controls.lyricsCached);
  }

  @override
  void dispose() {
    unawaited(_lyricsCached?.cancel());
    _controls
      ?..lyricsLoader = null
      ..lyricsReloader = null
      ..onOpen = null
      ..onDisable = null;
    super.dispose();
  }

  (int, int) _tones(AppearanceProvider appearance, Color accent) {
    if (accent != _accent) {
      _accent = accent;
      _accentTones = (
        appearance.theme(Brightness.dark).colorScheme.primary.toARGB32(),
        appearance.theme(Brightness.light).colorScheme.primary.toARGB32(),
      );
    }
    return _accentTones;
  }

  @override
  Widget build(BuildContext context) {
    final controls = _controls;
    if (controls == null) return widget.child;
    final prefs = context.select<PreferencesProvider, AppPreferences>(
      (p) => p.prefs,
    );
    final appearance = context.read<AppearanceProvider>();
    final accent = context.select<AppearanceProvider, Color>((a) => a.accent);
    final (
      onDark,
      onLight,
    ) = prefs.taskbarLyricsColor == TaskbarLyricsColor.accent
        ? _tones(appearance, accent)
        : _accentTones;
    final l10n = context.l10n;
    controls.configure(
      enabled: prefs.taskbarLyrics,
      bilingual: prefs.lyricsBilingual,
      // Same switch as the in-app word-synced view: the rich lyrics master
      // switch + word-by-word karaoke sweep
      karaoke: prefs.richLyricsEnabled && prefs.lyricsKaraoke,
      locale: Localizations.localeOf(context).toLanguageTag(),
      style: TaskbarLyricsStyle(
        mode: prefs.taskbarLyricsColor,
        customColor: prefs.taskbarLyricsCustomColor,
        accentOnDark: onDark,
        accentOnLight: onLight,
        opacity: prefs.taskbarLyricsOpacity,
        fontScale: prefs.taskbarLyricsFontScale,
        offset: prefs.taskbarLyricsOffset,
        particles: context.reduceMotion || context.tokens.powerSaving
            ? LyricsParticles.off
            : prefs.taskbarLyricsParticles,
        openLabel: l10n.taskbarLyricsMenuOpen,
        refetchLabel: l10n.taskbarLyricsMenuRefetch,
        disableLabel: l10n.taskbarLyricsMenuDisable,
      ),
    );
    return widget.child;
  }
}

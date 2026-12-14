import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/app_preferences.dart';
import '../../providers/preferences_provider.dart';
import '../../providers/spotify_provider.dart';

/// The lyrics-related preferences that decide which lyrics get resolved.
@immutable
class LyricsPreferenceSnapshot {
  final bool richLyricsEnabled;
  final bool bilingual;
  final bool preferRich;
  final bool autoPronunciation;
  final String amllMirrorUrl;
  final bool fallback;
  final List<LyricsSource> sourceOrder;
  final int cacheTtlDays;

  LyricsPreferenceSnapshot.of(AppPreferences prefs)
    : richLyricsEnabled = prefs.richLyricsEnabled,
      bilingual = prefs.lyricsBilingual,
      preferRich = prefs.lyricsPreferRich,
      autoPronunciation = prefs.lyricsAutoPronunciation,
      amllMirrorUrl = prefs.amllMirrorUrl,
      fallback = prefs.lyricsFallback,
      sourceOrder = prefs.lyricsSourceOrder,
      cacheTtlDays = prefs.lyricsCacheTtlDays;

  /// Whether moving from [previous] to this snapshot can change the lyrics
  /// that would be resolved for a track, so cached results must be dropped.
  ///
  /// Turning an option off never requires a new lookup: the extra data it
  /// added (translations, pronunciation) is simply hidden. Options that only
  /// matter with rich lyrics on are ignored while rich lyrics are off.
  bool requiresReResolveSince(LyricsPreferenceSnapshot previous) {
    final richChanged = richLyricsEnabled != previous.richLyricsEnabled;
    final orderChanged = !listEquals(sourceOrder, previous.sourceOrder);
    final bilingualTurnedOn = bilingual && !previous.bilingual;
    final preferRichChanged =
        richLyricsEnabled && preferRich != previous.preferRich;
    final pronunciationTurnedOn =
        richLyricsEnabled && autoPronunciation && !previous.autoPronunciation;
    final mirrorChanged =
        richLyricsEnabled && amllMirrorUrl != previous.amllMirrorUrl;
    final fallbackChanged = fallback != previous.fallback;
    return richChanged ||
        bilingualTurnedOn ||
        preferRichChanged ||
        pronunciationTurnedOn ||
        mirrorChanged ||
        fallbackChanged ||
        orderChanged;
  }

  /// Whether the lyrics cache lifetime changed since [previous].
  bool cacheTtlChangedSince(LyricsPreferenceSnapshot previous) =>
      cacheTtlDays != previous.cacheTtlDays;
}

/// Keeps [spotify]'s resolved lyrics in step with the lyrics preferences.
///
/// Drops resolved lyrics when a change can alter the result, and sweeps the
/// persistent cache when its lifetime changes.
void bindLyricsPreferences({
  required PreferencesProvider preferences,
  required SpotifyProvider spotify,
}) {
  var previous = LyricsPreferenceSnapshot.of(preferences.prefs);
  preferences.addListener(() {
    final next = LyricsPreferenceSnapshot.of(preferences.prefs);
    final reResolve = next.requiresReResolveSince(previous);
    final ttlChanged = next.cacheTtlChangedSince(previous);
    previous = next;
    if (reResolve) spotify.invalidateResolvedLyrics();
    if (ttlChanged) unawaited(spotify.sweepExpiredLyricsCache());
  });
}

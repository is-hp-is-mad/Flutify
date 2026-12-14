import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/app_preferences.dart';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import 'lyrics_language.dart';

class LyricsTranslation {
  final List<String> lines;
  final LyricsProvider provider;

  const LyricsTranslation(this.lines, this.provider);

  /// Blank lines and instrumental breaks need no translation; as long as any
  /// lyric line is missing one, fallback sources may still be queried.
  bool isCompleteFor(SpotifyLyrics lyrics) =>
      lines.length == lyrics.lines.length &&
      lyrics.lines.indexed.every(
        (entry) => !_hasWords(entry.$2) || lines[entry.$1].trim().isNotEmpty,
      );

  /// Only accepts candidates that cover more lyric lines without losing any
  /// position that already has a translation. Replaces the whole set instead
  /// of stitching across sources, keeping attribution and translation style
  /// accurate.
  bool improvesCoverageOf(LyricsTranslation? previous, SpotifyLyrics lyrics) {
    if (lines.length != lyrics.lines.length) return false;
    var added = false;
    for (final (i, line) in lyrics.lines.indexed) {
      if (!_hasWords(line)) continue;
      final next = lines[i].trim().isNotEmpty;
      final before =
          previous?.lines.elementAtOrNull(i)?.trim().isNotEmpty ?? false;
      if (before && !next) return false;
      added |= next && !before;
    }
    return added;
  }

  static bool _hasWords(LyricLine line) =>
      line.words.trim().isNotEmpty && line.words.trim() != '♪';
}

typedef TranslationLookup =
    Future<LyricsTranslation?> Function(
      LyricsQuery query,
      SpotifyLyrics lyrics,
      String target,
    );

/// Select source-provided translations and pronunciation (romanization / ruby)
/// visibility state. There is no machine translation here.
class LyricsTranslationController extends ChangeNotifier {
  final TranslationLookup? lookup;
  LyricsTranslationController({this.lookup});

  SpotifyLyrics? _lyrics;
  LyricsQuery? _query;
  String _target = '';
  String _trackKey = '';
  String _settingsKey = '';
  String _translationSettingsKey = '';
  int _revision = 0;
  bool _disposed = false;
  bool _cancelled = false;
  bool _attempted = false;
  bool busy = false;
  bool failed = false;
  LyricsTranslation? _translation;

  bool _autoPronunciation = false;
  bool? _manualAutoPronunciation;
  bool _showPronunciation = false;
  bool _pronunciationUserOverride = false;

  List<String>? get lines => _translation?.lines;

  /// The service the current translation actually came from; built-in
  /// translations report [LyricsProvider.spotify]. Use it to show the
  /// translation source; do not infer it from the lyrics source (this is what
  /// decides whether same-source credits are merged).
  LyricsProvider? get source => _translation?.provider;

  bool get fromLrclib => source == LyricsProvider.lrclib;
  bool get fromNetease => source == LyricsProvider.netease;
  bool get fromQqMusic => source == LyricsProvider.qqMusic;
  bool get fromAmllTtml => source == LyricsProvider.amllTtml;
  bool get available => _lyrics != null && _lyrics!.lines.isNotEmpty;

  /// Lyrics for the current track have finished loading (possibly with a
  /// definite "no lyrics" result).
  bool get loaded => _lyrics != null;

  /// The current track (used when switching the lyrics source).
  LyricsQuery? get query => _query;

  /// The source the displayed original lyrics actually came from; null until
  /// loaded.
  LyricsProvider? get lyricsProvider => _lyrics?.provider;
  bool get unavailable =>
      _attempted && !failed && !busy && _translation == null;

  /// Whether a translation is currently shown.
  bool get showTranslation => _translation != null;

  /// Whether the current lyrics have any line-level or per-word pronunciation /
  /// romanization track.
  bool get pronunciationAvailable => hasPronunciationIn(_lyrics);

  /// Whether the pronunciation / romanization track should be shown now.
  bool get showPronunciation => pronunciationAvailable && _showPronunciation;

  /// Whether to turn on pronunciation automatically when lyrics with a
  /// pronunciation track load.
  bool get autoPronunciation => _autoPronunciation;
  set autoPronunciation(bool value) {
    _manualAutoPronunciation = value;
    if (_autoPronunciation == value) return;
    _autoPronunciation = value;
    if (!_pronunciationUserOverride && pronunciationAvailable) {
      _showPronunciation = value;
    }
    notifyListeners();
  }

  /// Whether the current lyrics include an official/embedded translation.
  bool get hasOfficialTranslation =>
      _lyrics != null && official(_lyrics!, _target) != null;

  /// Whether the current track can try to show or fetch a translation (decides
  /// between a single toggle and the two-item translation / pronunciation
  /// menu).
  bool get canTranslate =>
      available &&
      (showTranslation ||
          busy ||
          hasOfficialTranslation ||
          (lookup != null && !unavailable));

  /// True when translation or pronunciation is on (or a translation is being
  /// fetched); used to highlight the bottom auxiliary button.
  bool get anyAuxiliaryActive => showTranslation || busy || showPronunciation;

  static bool hasPronunciationIn(SpotifyLyrics? lyrics) {
    if (lyrics == null) return false;
    for (final line in lyrics.lines) {
      if (line.pronunciation.trim().isNotEmpty) return true;
      if (line.backgroundPronunciation.trim().isNotEmpty) return true;
      for (final word in line.wordTimings) {
        if (word.pronunciation.trim().isNotEmpty) return true;
      }
      for (final word in line.backgroundWords) {
        if (word.pronunciation.trim().isNotEmpty) return true;
      }
    }
    return false;
  }

  void togglePronunciation() {
    if (_disposed || !pronunciationAvailable) return;
    _pronunciationUserOverride = true;
    _showPronunciation = !_showPronunciation;
    notifyListeners();
  }

  void setShowPronunciation(bool value) {
    if (_disposed) return;
    _pronunciationUserOverride = true;
    if (_showPronunciation == value) return;
    _showPronunciation = value;
    notifyListeners();
  }

  static LyricsTranslation? official(SpotifyLyrics lyrics, String target) {
    final normalized = LyricsLanguage.normalize(target);
    LyricsTranslation? best;
    final alternatives = [...lyrics.alternatives]
      ..sort((a, b) {
        int rank(LyricsAlternative a) =>
            LyricsLanguage.normalize(a.language) == normalized ? 0 : 1;
        return rank(a).compareTo(rank(b));
      });
    for (final alternative in alternatives) {
      if (alternative.lines.length != lyrics.lines.length ||
          !alternative.lines.any((line) => line.trim().isNotEmpty)) {
        continue;
      }
      final code = LyricsLanguage.of(
        alternative.language,
        alternative.lines.join('\n'),
      );
      if (!LyricsLanguage.matches(code, normalized)) continue;
      if (listEquals(
        alternative.lines,
        lyrics.lines.map((line) => line.words).toList(),
      )) {
        continue;
      }
      final candidate = LyricsTranslation(
        List.unmodifiable(alternative.lines),
        LyricsProvider.spotify,
      );
      if (candidate.improvesCoverageOf(best, lyrics)) best = candidate;
      if (best?.isCompleteFor(lyrics) ?? false) return best;
    }
    final inline = lyrics.lines.map((line) => line.translation).toList();
    final code = LyricsLanguage.of('und', inline.join('\n'));
    if (inline.any((line) => line.trim().isNotEmpty) &&
        LyricsLanguage.matches(code, normalized)) {
      final candidate = LyricsTranslation(
        List.unmodifiable(inline),
        lyrics.translationProvider ?? lyrics.provider,
      );
      if (candidate.improvesCoverageOf(best, lyrics)) best = candidate;
    }
    return best;
  }

  void configure(
    SpotifyLyrics? lyrics,
    AppPreferences prefs,
    String locale, {
    LyricsQuery? query,
    bool? autoPronunciation,
  }) {
    if (_disposed) return;
    final code = LyricsLanguage.normalize(locale);
    final target = code == 'zh' ? 'zh-Hans' : code;
    final trackKey = query == null
        ? ''
        : '${query.trackId}|${query.title}|${query.artist}';
    final effectiveAutoPron =
        autoPronunciation ??
        _manualAutoPronunciation ??
        (prefs.richLyricsEnabled && prefs.lyricsAutoPronunciation);
    final translationSettingsKey =
        '${prefs.lyricsAutoTranslate}|${prefs.lyricsExcludeInterfaceLanguage}|'
        '${prefs.lyricsExcludedLanguages.join(',')}|${prefs.lyricsFallback}|${prefs.lyricsBilingual}|'
        '${prefs.lyricsSourceOrder.map((s) => s.name).join(',')}';
    final settingsKey =
        '$translationSettingsKey|${prefs.richLyricsEnabled}|${prefs.lyricsAutoPronunciation}|$effectiveAutoPron';
    if (identical(lyrics, _lyrics) &&
        target == _target &&
        trackKey == _trackKey &&
        settingsKey == _settingsKey) {
      return;
    }
    final changedSong = trackKey != _trackKey;
    final autoPronChanged = effectiveAutoPron != _autoPronunciation;
    final changedContent =
        changedSong ||
        !identical(lyrics, _lyrics) ||
        target != _target ||
        translationSettingsKey != _translationSettingsKey;
    _lyrics = lyrics;
    _query = query;
    _target = target;
    _trackKey = trackKey;
    _settingsKey = settingsKey;
    _translationSettingsKey = translationSettingsKey;
    _autoPronunciation = effectiveAutoPron;
    if (changedSong) {
      _cancelled = false;
      _pronunciationUserOverride = false;
    } else if (autoPronChanged ||
        (!prefs.richLyricsEnabled &&
            autoPronunciation == null &&
            _manualAutoPronunciation == null)) {
      // React immediately when the user explicitly toggles "auto show
      // pronunciation" or turns off the rich lyrics master switch in settings;
      // a later manual toggle-off for this track still takes priority.
      _pronunciationUserOverride = false;
    }
    if (!_pronunciationUserOverride) {
      _showPronunciation = _autoPronunciation && hasPronunciationIn(lyrics);
    } else if (!hasPronunciationIn(lyrics)) {
      _showPronunciation = false;
    }
    if (changedContent) {
      _revision++;
      busy = failed = _attempted = false;
      _translation = null;
    }
    notifyListeners();
    if (!changedContent ||
        lyrics == null ||
        _cancelled ||
        !prefs.lyricsAutoTranslate) {
      return;
    }
    final source = LyricsLanguage.of(
      lyrics.language,
      lyrics.lines.map((l) => l.words).join('\n'),
    );
    if (prefs.lyricsExcludeInterfaceLanguage &&
        LyricsLanguage.excluded(source, target)) {
      return;
    }
    if (prefs.lyricsExcludedLanguages.any(
      (code) => LyricsLanguage.excluded(source, code),
    )) {
      return;
    }
    unawaited(translate());
  }

  Future<void> translate() async {
    final lyrics = _lyrics;
    if (_disposed || lyrics == null || lyrics.lines.isEmpty || busy) return;
    _cancelled = false;
    failed = false;
    _attempted = true;
    final revision = ++_revision;
    _translation = official(lyrics, _target);
    if (_translation?.isCompleteFor(lyrics) ?? false) {
      notifyListeners();
      return;
    }
    final query = _query;
    if (lookup == null || query == null) {
      notifyListeners();
      return;
    }
    busy = true;
    notifyListeners();
    try {
      final result = await lookup!(query, lyrics, _target);
      if (_disposed || revision != _revision) return;
      if (result?.improvesCoverageOf(_translation, lyrics) ?? false) {
        _translation = result;
      }
    } catch (_) {
      if (_disposed || revision != _revision) return;
      // A failed gap fill must not turn a still-readable partial translation
      // into a failed translation for the whole track.
      failed = _translation == null;
    }
    if (_disposed || revision != _revision) return;
    busy = false;
    notifyListeners();
  }

  void cancel() {
    _revision++;
    _cancelled = true;
    busy = failed = _attempted = false;
    _translation = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    super.dispose();
  }
}

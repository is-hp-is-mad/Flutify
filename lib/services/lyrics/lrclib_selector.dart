import '../../models/lyrics_query.dart';
import 'artist_match.dart';
import 'lrclib_candidate.dart';
import 'lyric_script.dart';
import 'lyrics_title.dart';
import 'translation_filter.dart';
import 'zh_script.dart';

/// The selected lyrics: the LRC original (converted between Simplified and
/// Traditional as needed) and the detected song language.
class LrclibSelection {
  final String synced;
  final LyricLang lang;

  const LrclibSelection(this.synced, this.lang);
}

/// Picks the synced lyrics in the "original language" out of LRCLIB's
/// candidates (ported from "taskbar lyrics").
///
/// Rules:
/// - Song language = the original singer's language, decided by the
///   majority language among the song's candidate lyrics: the original words
///   have the most copies in the database, and translations /
///   transliterations are the minority. Title / artist only break ties
///   (Spotify localizes artist names, and J-pop often uses English titles,
///   so going by them alone would pair English songs with Japanese
///   translations). Bilingual candidates are split first (see
///   `translation_merge.dart`), and voting / scoring only look at the
///   original part;
/// - Candidates whose artist doesn't match ([ArtistMatcher]; a different song
///   with the same title) are excluded outright: the wrong song is worse
///   than no lyrics;
/// - Translated versions, romanizations and fully mixed lyrics
///   ([TranslationFilter]) drop to a "second best" tier, used only when
///   there's no other choice;
/// - Scoring: language match is the main term, with bonuses for a matching
///   artist, identical title and close duration; for Chinese, the
///   Simplified/Traditional form is also aligned to the title / artist.
class LrclibSelector {
  LrclibSelector._();

  /// Candidates whose artist is comparable but doesn't match.
  static bool _otherArtist(LrclibCandidate c, LyricsQuery query) =>
      ArtistMatcher.compare(query.artist, c.artistName) == ArtistMatch.mismatch;

  /// When title + artist have more Traditional-only characters than
  /// Simplified ones, the song is taken to want Traditional lyrics.
  static bool wantsTraditional(LyricsQuery query) {
    final meta = '${query.title} ${query.artist}';
    final trad = ZhScript.countTraditional(meta);
    return trad > 0 && trad > ZhScript.countSimplified(meta);
  }

  static LrclibSelection? select(List<LrclibCandidate> all, LyricsQuery query) {
    var candidates = [
      for (final c in all)
        if (!_otherArtist(c, query)) c,
    ];
    final title = query.title;
    final durSec = query.durationMs / 1000;

    // With artist info missing (e.g. a Connect remote track not filled in
    // yet) there are a lot of same-name songs: only accept candidates with an
    // identical title and matching duration (±5s); if the duration is missing
    // too, better to show no lyrics (the wrong song is worse than none).
    if (query.artist.trim().isEmpty) {
      candidates = [
        for (final c in candidates)
          if (_sameTitle(c.trackName, title) &&
              durSec > 0 &&
              c.duration > 0 &&
              (c.duration - durSec).abs() <= 5)
            c,
      ];
      if (candidates.isEmpty) return null;
    }

    // Instrumental guard: when a candidate matching title + artist + duration
    // is marked instrumental and there's no equally matching version with
    // lyrics, the song is judged instrumental and gets no lyrics (better none
    // than forcing a same-name song's lyrics onto an instrumental).
    if (_isInstrumental(candidates, query)) return null;

    final wantHant = wantsTraditional(query);
    for (final c in candidates) {
      c.rejected = c.lines.isNotEmpty && TranslationFilter.isRejected(c, title);
    }
    final target = decideSongLang(candidates, query);

    LrclibCandidate? best, alt;
    var bestScore = double.negativeInfinity, altScore = double.negativeInfinity;
    for (final c in candidates) {
      if (c.lines.isEmpty) continue;
      final score =
          _score(c, target, title, durSec, wantHant) +
          (_sameArtist(c, query) ? 15 : 0);
      if (c.rejected) {
        if (score - 40 > altScore) {
          altScore = score - 40;
          alt = c;
        }
      } else if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }
    // When the translation rules eliminated everything, settle for second
    // best: some lyrics beat none
    final pick = best ?? alt;
    if (pick == null) return null;

    // Simplified/Traditional alignment: when Simplified is wanted but the
    // database only has Traditional (or vice versa), convert character by
    // character without changing the script
    var synced = pick.synced;
    if (target == LyricLang.zh) {
      final t = ZhScript.countTraditional(synced),
          s = ZhScript.countSimplified(synced);
      if (!wantHant && t >= 3 && t > s) {
        synced = ZhScript.convert(synced, toSimplified: true);
      } else if (wantHant && s >= 3 && s > t) {
        synced = ZhScript.convert(synced, toSimplified: false);
      }
    }
    return LrclibSelection(synced, target);
  }

  /// Song language: candidate lyrics vote by language (votes from an
  /// identical title and matching duration weigh more), and the title /
  /// artist text each cast a small vote.
  static LyricLang decideSongLang(
    List<LrclibCandidate> candidates,
    LyricsQuery query,
  ) {
    final votes = <LyricLang, double>{};
    void vote(LyricLang lang, double w) {
      if (lang == LyricLang.unknown) return;
      votes[lang] = (votes[lang] ?? 0) + w;
    }

    final durSec = query.durationMs / 1000;
    for (final c in candidates) {
      if (c.lines.isEmpty || c.rejected || _otherArtist(c, query)) continue;
      var w = 1.0;
      if (_sameTitle(c.trackName, query.title)) w += 1;
      if (_sameArtist(c, query)) w += 1;
      if (durSec > 0 && c.duration > 0) {
        final dd = (c.duration - durSec).abs();
        if (dd <= 3) {
          w += 1;
        } else if (dd > 20) {
          w *= 0.3; // A large duration gap likely means another song / version
        }
      }
      vote(lyricLang(c.originalText), w);
    }
    vote(detectLang(query.title), 1.5);
    vote(detectLang(query.artist), 0.5);

    var best = LyricLang.unknown;
    var bestV = 0.0;
    votes.forEach((lang, v) {
      if (v > bestV) {
        bestV = v;
        best = lang;
      }
    });
    return best;
  }

  static double _score(
    LrclibCandidate c,
    LyricLang target,
    String title,
    double durSec,
    bool wantHant,
  ) {
    var score = langScore(target, c.originalText);
    if (target == LyricLang.zh) {
      final t = ZhScript.countTraditional(c.originalText),
          s = ZhScript.countSimplified(c.originalText);
      if (t >= 3 || s >= 3) score += (t > s) == wantHant ? 10 : -25;
    }
    if (_sameTitle(c.trackName, title)) score += 12;
    if (durSec > 0 && c.duration > 0) {
      final dd = (c.duration - durSec).abs();
      if (dd <= 3) {
        score += 10;
      } else if (dd <= 8) {
        score += 4;
      } else if (dd > 20) {
        score -= 15;
      }
    }
    return score;
  }

  /// Decides whether the current track is instrumental: there is an
  /// instrumental candidate with an "exact match" (identical title, matching
  /// artist, duration within 5 seconds), and no equally exact candidate with
  /// lyrics (the same song often has both kinds of records in the database;
  /// the one with lyrics wins).
  static bool _isInstrumental(
    List<LrclibCandidate> candidates,
    LyricsQuery query,
  ) {
    final durSec = query.durationMs / 1000;
    bool exact(LrclibCandidate c) =>
        _sameTitle(c.trackName, query.title) &&
        _sameArtist(c, query) &&
        (durSec <= 0 || c.duration <= 0 || (c.duration - durSec).abs() <= 5);
    var instrumentalExact = false;
    for (final c in candidates) {
      if (!exact(c)) continue;
      if (c.instrumental) {
        instrumentalExact = true;
      } else if (c.lines.isNotEmpty) {
        return false; // An exact match with lyrics exists: not instrumental
      }
    }
    return instrumentalExact;
  }

  static bool _sameArtist(LrclibCandidate c, LyricsQuery query) =>
      ArtistMatcher.compare(query.artist, c.artistName) == ArtistMatch.match;

  static bool _sameTitle(String a, String b) =>
      LyricsTitle.search(a).toLowerCase() ==
      LyricsTitle.search(b).toLowerCase();
}

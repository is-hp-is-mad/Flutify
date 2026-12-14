import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import 'artist_match.dart';
import 'lrc_parser.dart';
import 'lyric_script.dart';
import 'lyrics_language.dart';
import 'netease_translation_source.dart';
import 'rich_lyrics_mapper.dart';
import 'translation_merge.dart';

/// Result of a synced-lyrics lookup from a community source (AMLL / QQ
/// Music / NetEase Cloud Music): a null [lyrics] means nothing was found;
/// [networkError] means "not found" may just be a network problem, so the
/// caller doesn't cache this result.
class SourceLyricsLookup {
  final SpotifyLyrics? lyrics;
  final bool networkError;

  /// The platform track this source matched, for an AMLL TTML DB lookup by
  /// platform ID; null when there is none.
  final PlatformTrackId? platformId;

  const SourceLyricsLookup(
    this.lyrics, {
    this.networkError = false,
    this.platformId,
  });
}

/// The music platform track ID a source matched. AMLL TTML DB also indexes
/// hand-tuned word-synced lyrics by QQ Music songmid and NetEase Cloud Music
/// song ID; the same song often has several version IDs on Spotify (single /
/// album), so when a lookup by Spotify ID fails this can be used instead.
class PlatformTrackId {
  /// AMLL TTML DB platform name: `qq` (QQ Music songmid) or `ncm` (NetEase
  /// Cloud Music song ID).
  final String platform;
  final String id;

  const PlatformTrackId.qq(this.id) : platform = 'qq';
  const PlatformTrackId.netease(this.id) : platform = 'ncm';

  @override
  bool operator ==(Object other) =>
      other is PlatformTrackId && other.platform == platform && other.id == id;

  @override
  int get hashCode => Object.hash(platform, id);

  @override
  String toString() => '$platform:$id';
}

/// A source that can provide translations as well as original lyrics (with
/// translation / pronunciation / word-by-word timing).
abstract interface class OriginalLyricsSource {
  Future<SourceLyricsLookup> findLyrics(LyricsQuery query);
}

/// Combines the LRC (or enhanced LRC) original, the tlyric translation and
/// the romalrc pronunciation into one set of synced lyrics.
class CommunityLyrics {
  CommunityLyrics._();

  static bool isCreditLine(String words) =>
      RichLyricsMapper.isCreditLine(words);

  static final RegExp _titleLine = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$');
  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}]', unicode: true);

  /// QQ Music / NetEase Cloud Music often put "title - artist" as the first
  /// line (e.g. `Lemon - 米津玄師 (よねづ けんし)`); like Apple Music, we
  /// don't show it: within the first 30 seconds, if the first non-empty line
  /// matches the title or artist, it's removed.
  static SpotifyLyrics? stripTitleLine(
    SpotifyLyrics? lyrics,
    LyricsQuery query,
  ) {
    if (lyrics == null) return null;
    final i = lyrics.lines.indexWhere((l) => l.words.trim().isNotEmpty);
    if (i < 0 || lyrics.lines[i].startTimeMs > 30000) return lyrics;
    final m = _titleLine.firstMatch(lyrics.lines[i].words.trim());
    if (m == null) return lyrics;
    String norm(String s) => NeteaseTranslationSource.baseTitle(
      s,
    ).toLowerCase().replaceAll(_nonWord, '');
    final title = norm(m.group(1)!);
    if ((title.isEmpty || title != norm(query.title)) &&
        ArtistMatcher.compare(query.artist, m.group(2)!) != ArtistMatch.match) {
      return lyrics;
    }
    return SpotifyLyrics(
      syncType: lyrics.syncType,
      language: lyrics.language,
      provider: lyrics.provider,
      translationProvider: lyrics.translationProvider,
      alternatives: lyrics.alternatives,
      songwriters: lyrics.songwriters,
      lines: List.unmodifiable([...lyrics.lines]..removeAt(i)),
    );
  }

  /// At least this many non-empty lines are needed to count as lyrics
  /// (filters out things like `纯音乐，请欣赏`).
  static const int minLines = 4;

  static SpotifyLyrics? build(
    String lrc,
    String tlyric,
    LyricsProvider provider, {
    String roma = '',
  }) {
    final parsed = LrcParser.parseEnhanced(lrc, provider: provider);
    final lines = [
      for (final line in parsed.lines)
        if (!(line.startTimeMs <= 30000 && isCreditLine(line.words))) line,
    ];
    if (lines.where((l) => l.words.trim().isNotEmpty).length < minLines) {
      return null;
    }
    final text = TranslationMerge.originalText(lines);
    final lang = lyricLang(text);
    List<LyricLine>? translated;
    if (tlyric.trim().isNotEmpty && lang != LyricLang.zh) {
      translated = NeteaseTranslationSource.align(lrc, tlyric, lines);
      if (translated != null &&
          !LyricsLanguage.of(
            'und',
            translated.map((l) => l.words).join('\n'),
          ).startsWith('zh')) {
        translated = null;
      }
    }
    List<String>? pronunciations;
    if (roma.trim().isNotEmpty) {
      pronunciations = NeteaseTranslationSource.alignAuxiliary(
        LrcParser.parse(lrc),
        LrcParser.parse(roma),
        lines,
      );
    }
    final hasWordTimings = lines.any((l) => l.hasWordTimings);
    return SpotifyLyrics(
      syncType: hasWordTimings ? 'SYLLABLE_SYNCED' : 'LINE_SYNCED',
      provider: provider,
      translationProvider: translated == null ? null : provider,
      language: switch (lang) {
        LyricLang.zh => 'zh',
        LyricLang.ja => 'ja',
        LyricLang.ko => 'ko',
        _ => 'und',
      },
      lines: [
        for (final (i, l) in lines.indexed)
          l.copyWith(
            translation: translated?[i].words ?? l.translation,
            pronunciation: pronunciations?[i] ?? l.pronunciation,
          ),
      ],
    );
  }
}

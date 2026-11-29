import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import 'artist_match.dart';
import 'lrc_parser.dart';
import 'lyric_script.dart';
import 'lyrics_language.dart';
import 'netease_translation_source.dart';
import 'rich_lyrics_mapper.dart';
import 'translation_merge.dart';

/// 社区来源（AMLL / QQ 音乐 / 网易云）自带的同步歌词查询结果：[lyrics] 为 null 表示没找到；
/// [networkError] 表示没找到可能只是网络问题，调用方不缓存本次结果。
class SourceLyricsLookup {
  final SpotifyLyrics? lyrics;
  final bool networkError;

  /// 该来源匹配到的平台曲目，供 AMLL TTML DB 按平台 ID 补查；没有时为 null。
  final PlatformTrackId? platformId;

  const SourceLyricsLookup(
    this.lyrics, {
    this.networkError = false,
    this.platformId,
  });
}

/// 来源匹配到的音乐平台曲目 ID。AMLL TTML DB 也按 QQ 音乐 songmid、网易云歌曲 ID
/// 收录精校逐字歌词；同一首歌在 Spotify 上常有多个版本 ID（单曲 / 专辑），按 Spotify ID
/// 查不到时可以用它补查。
class PlatformTrackId {
  /// AMLL TTML DB 的平台名：`qq`（QQ 音乐 songmid）或 `ncm`（网易云歌曲 ID）。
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

/// 既能给译文、也能给原文（带译文 / 发音 / 逐字）的来源。
abstract interface class OriginalLyricsSource {
  Future<SourceLyricsLookup> findLyrics(LyricsQuery query);
}

/// 把 LRC（或增强型 LRC）原文、tlyric 译文与 romalrc 发音拼成一份同步歌词。
class CommunityLyrics {
  CommunityLyrics._();

  static bool isCreditLine(String words) => RichLyricsMapper.isCreditLine(words);

  static final RegExp _titleLine = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$');
  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}]', unicode: true);

  /// QQ 音乐 / 网易云常把「曲名 - 歌手」当作开头第一句（如「Lemon - 米津玄師 (よねづ けんし)」），
  /// 与 Apple Music 一样不显示：开头 30 秒内第一句非空行的曲名或歌手对得上就去掉。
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

  /// 至少要有这么多非空行才当作歌词（过滤「纯音乐，请欣赏」之类）。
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

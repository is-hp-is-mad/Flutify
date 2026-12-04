import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import 'lyrics_disk_cache.dart';

/// Lines use the original indices/timestamps, including empty instrumental
/// lines and repeated timestamps. Missing translations have empty words;
/// implementations return null for a miss and mark transient failures separately.
class TranslationSourceLookup {
  final List<LyricLine>? lines;
  final bool networkError;

  const TranslationSourceLookup(this.lines, {this.networkError = false});
}

/// 一次行级发音 / 罗马音查询结果：[lines] 与原文等长（缺失行为空串）；
/// [networkError] 区分瞬时网络错误与确定无发音。
class PronunciationSourceLookup {
  final List<String>? lines;
  final bool networkError;

  const PronunciationSourceLookup(this.lines, {this.networkError = false});
}

abstract interface class TranslationSource {
  LyricsProvider get provider;
  LyricsDiskCache? get cache;
  Future<TranslationSourceLookup> find(
    LyricsQuery query,
    List<LyricLine> originals,
  );
  Future<void> forget(LyricsQuery query);
}

/// 可提供外部行级发音 / 罗马音（如 QQ `roma`、网易云 `romalrc`/`yromalrc`）的来源。
abstract interface class PronunciationSource {
  LyricsProvider get provider;

  /// 仅从刚命中的会话缓存里对齐发音，绝不发起额外网络请求。
  List<String>? cachedPronunciation(
    LyricsQuery query,
    List<LyricLine> originals,
  );

  /// 主动查询并对齐行级发音（复用来回本地缓存）。
  Future<PronunciationSourceLookup> findPronunciation(
    LyricsQuery query,
    List<LyricLine> originals,
  );
}

import 'lyrics.dart';

/// 歌词来源，可在设置里拖拽调整优先级（越靠前越优先）。
///
/// 五个来源都可以给出原文（可带译文 / 发音），按先后顺序查找；中文译词按同样的顺序补全，
/// Spotify 自带的完整译文始终保留。
enum LyricsSource {
  amllTtml,
  spotify,
  qqMusic,
  netease,
  lrclib;

  /// 默认优先级：Spotify → AMLL TTML（原生逐字）→ QQ 音乐 → 网易云音乐 → LRCLIB。
  static const List<LyricsSource> defaultOrder = [
    spotify,
    amllTtml,
    qqMusic,
    netease,
    lrclib,
  ];

  /// 加入 AMLL 之前保存的顺序里没有它，读取时被补在末尾、排到 QQ / 网易云之后，
  /// 逐字歌词几乎总被 QQ 抢先。升级时一次性把它挪回默认位置（紧跟 Spotify）。
  static List<LyricsSource> withAmllAfterSpotify(List<LyricsSource> order) {
    final rest = [
      for (final s in order)
        if (s != amllTtml) s,
    ];
    final at = rest.indexOf(spotify);
    return List.unmodifiable(rest..insert(at < 0 ? 0 : at + 1, amllTtml));
  }

  /// 歌词实际来自的来源（[SpotifyLyrics.provider]）对应的可选来源。
  static LyricsSource of(LyricsProvider provider) => switch (provider) {
    LyricsProvider.spotify => spotify,
    LyricsProvider.amllTtml => amllTtml,
    LyricsProvider.qqMusic => qqMusic,
    LyricsProvider.netease => netease,
    LyricsProvider.lrclib => lrclib,
  };

  /// 按名称解析持久化的单个来源；未知名称返回 null。
  static LyricsSource? byName(Object? raw) {
    for (final source in values) {
      if (source.name == raw) return source;
    }
    return null;
  }

  /// 解析持久化的顺序：忽略未知与重复项，缺失的来源按默认顺序补在末尾。
  static List<LyricsSource> parseOrder(Object? raw) {
    final seen = <LyricsSource>{};
    if (raw is List) {
      for (final item in raw) {
        for (final source in values) {
          if (source.name == item) seen.add(source);
        }
      }
    }
    for (final source in defaultOrder) {
      seen.add(source);
    }
    return List.unmodifiable(seen);
  }
}

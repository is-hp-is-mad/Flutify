import 'lyrics.dart';

/// Lyrics sources; their priority can be reordered by dragging in settings
/// (earlier wins).
///
/// All five sources can provide the original text (optionally with
/// translation / pronunciation) and are tried in order; Chinese translations
/// are filled in the same order, and Spotify's own full translation is always
/// kept.
enum LyricsSource {
  amllTtml,
  spotify,
  qqMusic,
  netease,
  lrclib;

  /// Default priority: Spotify -> AMLL TTML (native word-synced) -> QQ Music
  /// -> NetEase Cloud Music -> LRCLIB.
  static const List<LyricsSource> defaultOrder = [
    spotify,
    amllTtml,
    qqMusic,
    netease,
    lrclib,
  ];

  /// Orders saved before AMLL was added do not include it, so on read it was
  /// appended at the end, after QQ / NetEase, and QQ almost always won the
  /// word-synced lyrics. On upgrade it is moved back to its default position
  /// (right after Spotify) once.
  static List<LyricsSource> withAmllAfterSpotify(List<LyricsSource> order) {
    final rest = [
      for (final s in order)
        if (s != amllTtml) s,
    ];
    final at = rest.indexOf(spotify);
    return List.unmodifiable(rest..insert(at < 0 ? 0 : at + 1, amllTtml));
  }

  /// The selectable source matching where the lyrics actually came from
  /// ([SpotifyLyrics.provider]).
  static LyricsSource of(LyricsProvider provider) => switch (provider) {
    LyricsProvider.spotify => spotify,
    LyricsProvider.amllTtml => amllTtml,
    LyricsProvider.qqMusic => qqMusic,
    LyricsProvider.netease => netease,
    LyricsProvider.lrclib => lrclib,
  };

  /// Parses a single persisted source by name; returns null for unknown
  /// names.
  static LyricsSource? byName(Object? raw) {
    for (final source in values) {
      if (source.name == raw) return source;
    }
    return null;
  }

  /// Parses the persisted order: ignores unknown and duplicate entries, and
  /// appends missing sources at the end in default order.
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

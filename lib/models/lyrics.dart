import 'package:flutter/foundation.dart';

/// 歌词行声部对齐方式（对齐 Apple Music 7.0 `C4011x.s0`）。
///
/// - [start]：对唱主声部（左对齐，最大宽度 85%）；
/// - [end]：对唱第二声部 / `Other`（右对齐，最大宽度 85%）；
/// - [full]：单人演唱 / `Group` 合唱 / 未标注声部（全宽 100%）。
enum LyricAlignment { start, end, full }

/// 单个逐字 / 逐音节时间片（用于卡拉 OK 扫光、弹簧上浮与逐词发音）。
@immutable
class LyricWord {
  final int startTimeMs;
  final int endTimeMs;
  final String text;

  /// 该词对应的发音 / 罗马音 / 拼音；无发音为空串。
  final String pronunciation;

  /// 是否为词间纯空白符（如拉丁语系词间空格）。
  final bool isWhitespace;

  const LyricWord({
    required this.startTimeMs,
    required this.endTimeMs,
    required this.text,
    this.pronunciation = '',
    this.isWhitespace = false,
  });

  int get durationMs => (endTimeMs - startTimeMs).clamp(0, 600000);

  LyricWord copyWith({
    int? startTimeMs,
    int? endTimeMs,
    String? text,
    String? pronunciation,
    bool? isWhitespace,
  }) => LyricWord(
    startTimeMs: startTimeMs ?? this.startTimeMs,
    endTimeMs: endTimeMs ?? this.endTimeMs,
    text: text ?? this.text,
    pronunciation: pronunciation ?? this.pronunciation,
    isWhitespace: isWhitespace ?? this.isWhitespace,
  );

  static int _parseInt(Object? raw) => raw is int
      ? raw
      : raw is num
      ? raw.round()
      : raw is String
      ? int.tryParse(raw) ?? 0
      : 0;

  factory LyricWord.fromJson(Map<String, dynamic> json) {
    final start = _parseInt(json['startTimeMs']);
    final end = _parseInt(json['endTimeMs']);
    return LyricWord(
      startTimeMs: start,
      endTimeMs: end < start ? start : end,
      text: json['text'] as String? ?? '',
      pronunciation: json['pronunciation'] as String? ?? '',
      isWhitespace: json['isWhitespace'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'startTimeMs': startTimeMs,
    'endTimeMs': endTimeMs,
    'text': text,
    if (pronunciation.isNotEmpty) 'pronunciation': pronunciation,
    if (isWhitespace) 'isWhitespace': isWhitespace,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricWord &&
          other.startTimeMs == startTimeMs &&
          other.endTimeMs == endTimeMs &&
          other.text == text &&
          other.pronunciation == pronunciation &&
          other.isWhitespace == isWhitespace;

  @override
  int get hashCode => Object.hash(
    startTimeMs,
    endTimeMs,
    text,
    pronunciation,
    isWhitespace,
  );
}

class LyricLine {
  final int startTimeMs;

  /// 本行结束时间（毫秒）；普通 LRC / Spotify 逐行源可能为 null。
  final int? endTimeMs;

  /// 整行主唱完整拼接纯文本（供任务栏、蓝牙车机、无障碍及逐行回退直接读取）。
  final String words;

  /// 本行原文对应的译文（双语对照歌词拆分或富歌词内嵌而来）；无译文为空串。
  final String translation;

  /// 本行整行发音 / 罗马音 / 拼音；无发音为空串。
  final String pronunciation;
  final List<String> syllables;

  /// 主唱逐词 / 逐音节时间轴（TTML / QRC / YRC / 增强 LRC）。
  final List<LyricWord> wordTimings;

  /// 背景人声伴唱（`x-bg`）逐词时间轴。
  final List<LyricWord> backgroundWords;

  /// 背景人声伴唱纯文本。
  final String backgroundText;

  /// 背景人声伴唱译文。
  final String backgroundTranslation;

  /// 背景人声伴唱发音 / 罗马音。
  final String backgroundPronunciation;

  /// 演唱者声部标识（如 TTML `ttm:agent="v1"`）。
  final String? agentId;

  /// 对唱声部对齐方式。
  final LyricAlignment alignment;

  const LyricLine({
    required this.startTimeMs,
    this.endTimeMs,
    required this.words,
    this.translation = '',
    this.pronunciation = '',
    this.syllables = const [],
    this.wordTimings = const [],
    this.backgroundWords = const [],
    this.backgroundText = '',
    this.backgroundTranslation = '',
    this.backgroundPronunciation = '',
    this.agentId,
    this.alignment = LyricAlignment.full,
  });

  bool get hasWordTimings => wordTimings.isNotEmpty;

  bool get hasBackgroundVocals =>
      backgroundWords.isNotEmpty || backgroundText.trim().isNotEmpty;

  LyricLine copyWith({
    int? startTimeMs,
    int? endTimeMs,
    bool clearEndTimeMs = false,
    String? words,
    String? translation,
    String? pronunciation,
    List<String>? syllables,
    List<LyricWord>? wordTimings,
    List<LyricWord>? backgroundWords,
    String? backgroundText,
    String? backgroundTranslation,
    String? backgroundPronunciation,
    String? agentId,
    bool clearAgentId = false,
    LyricAlignment? alignment,
  }) => LyricLine(
    startTimeMs: startTimeMs ?? this.startTimeMs,
    endTimeMs: clearEndTimeMs ? null : (endTimeMs ?? this.endTimeMs),
    words: words ?? this.words,
    translation: translation ?? this.translation,
    pronunciation: pronunciation ?? this.pronunciation,
    syllables: syllables ?? this.syllables,
    wordTimings: wordTimings ?? this.wordTimings,
    backgroundWords: backgroundWords ?? this.backgroundWords,
    backgroundText: backgroundText ?? this.backgroundText,
    backgroundTranslation: backgroundTranslation ?? this.backgroundTranslation,
    backgroundPronunciation:
        backgroundPronunciation ?? this.backgroundPronunciation,
    agentId: clearAgentId ? null : (agentId ?? this.agentId),
    alignment: alignment ?? this.alignment,
  );

  static int? _parseNullableInt(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return raw;
    if (raw is num) return raw.round();
    if (raw is String) return int.tryParse(raw);
    return null;
  }

  static List<LyricWord> _parseWords(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          LyricWord.fromJson(item)
        else if (item is Map)
          LyricWord.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  static LyricAlignment _parseAlignment(Object? raw) {
    if (raw is String) {
      for (final v in LyricAlignment.values) {
        if (v.name == raw) return v;
      }
    }
    return LyricAlignment.full;
  }

  factory LyricLine.fromJson(Map<String, dynamic> json) {
    return LyricLine(
      startTimeMs: _parseNullableInt(json['startTimeMs']) ?? 0,
      endTimeMs: _parseNullableInt(json['endTimeMs']),
      words: json['words'] as String? ?? '',
      translation: json['translation'] as String? ?? '',
      pronunciation: json['pronunciation'] as String? ?? '',
      syllables:
          (json['syllables'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      wordTimings: _parseWords(json['wordTimings']),
      backgroundWords: _parseWords(json['backgroundWords']),
      backgroundText: json['backgroundText'] as String? ?? '',
      backgroundTranslation: json['backgroundTranslation'] as String? ?? '',
      backgroundPronunciation: json['backgroundPronunciation'] as String? ?? '',
      agentId: json['agentId'] as String?,
      alignment: _parseAlignment(json['alignment']),
    );
  }

  Map<String, dynamic> toJson() => {
    'startTimeMs': startTimeMs,
    if (endTimeMs != null) 'endTimeMs': endTimeMs,
    'words': words,
    'translation': translation,
    if (pronunciation.isNotEmpty) 'pronunciation': pronunciation,
    'syllables': syllables,
    if (wordTimings.isNotEmpty)
      'wordTimings': [for (final w in wordTimings) w.toJson()],
    if (backgroundWords.isNotEmpty)
      'backgroundWords': [for (final w in backgroundWords) w.toJson()],
    if (backgroundText.isNotEmpty) 'backgroundText': backgroundText,
    if (backgroundTranslation.isNotEmpty)
      'backgroundTranslation': backgroundTranslation,
    if (backgroundPronunciation.isNotEmpty)
      'backgroundPronunciation': backgroundPronunciation,
    if (agentId != null && agentId!.isNotEmpty) 'agentId': agentId,
    if (alignment != LyricAlignment.full) 'alignment': alignment.name,
  };
}

/// 歌词来源：Spotify 官方、AMLL TTML 富歌词库、QQ 音乐、网易云音乐或 LRCLIB。
enum LyricsProvider { spotify, lrclib, netease, qqMusic, amllTtml }

/// 来源提供的其他语言译词，按下标对应原歌词（包括间奏空行）。
class LyricsAlternative {
  final String language;
  final List<String> lines;

  const LyricsAlternative({required this.language, required this.lines});

  static LyricsAlternative? fromJson(Object? json) {
    if (json is! Map) return null;
    final language = json['language'];
    final lines = json['lines'];
    if (language is! String ||
        language.isEmpty ||
        lines is! List ||
        lines.any((line) => line is! String)) {
      return null;
    }
    return LyricsAlternative(
      language: language,
      lines: List<String>.unmodifiable(lines.cast<String>()),
    );
  }

  Map<String, dynamic> toJson() => {'language': language, 'lines': lines};
}

class SpotifyLyrics {
  /// `'SYLLABLE_SYNCED'`, `'LINE_SYNCED'`, or `'UNSYNCED'`.
  final String syncType;
  final List<LyricLine> lines;
  final String language;
  final LyricsProvider provider;
  final LyricsProvider? translationProvider;
  final List<LyricsAlternative> alternatives;

  /// 词曲作者署名列表（来自 TTML `<itunes:songwriters>`、YRC 元数据或 QRC 署名行）。
  final List<String> songwriters;

  const SpotifyLyrics({
    this.syncType = 'LINE_SYNCED',
    this.lines = const [],
    this.language = 'und',
    this.provider = LyricsProvider.spotify,
    this.translationProvider,
    this.alternatives = const [],
    this.songwriters = const [],
  });

  /// 有同步时间轴、可以随播放滚动的歌词（兼容逐行与逐字，保障任务栏与蓝牙车机零回归）。
  bool get isSynced =>
      (syncType == 'LINE_SYNCED' || syncType == 'SYLLABLE_SYNCED') &&
      lines.isNotEmpty;

  /// 具备逐字 / 逐音节时间轴的富同步歌词。
  bool get isSyllableSynced =>
      syncType == 'SYLLABLE_SYNCED' && lines.any((l) => l.hasWordTimings);

  static LyricsProvider? _parseProvider(Object? raw) {
    if (raw is String) {
      for (final p in LyricsProvider.values) {
        if (p.name == raw) return p;
      }
    }
    return null;
  }

  factory SpotifyLyrics.fromJson(Map<String, dynamic> json) {
    final lyricsData = json['lyrics'] is Map<String, dynamic>
        ? json['lyrics'] as Map<String, dynamic>
        : json;

    return SpotifyLyrics(
      syncType: lyricsData['syncType'] as String? ?? 'LINE_SYNCED',
      language: lyricsData['language'] as String? ?? 'und',
      provider:
          _parseProvider(lyricsData['provider']) ?? LyricsProvider.spotify,
      translationProvider: _parseProvider(lyricsData['translationProvider']),
      alternatives: lyricsData['alternatives'] is List
          ? [
              for (final entry in lyricsData['alternatives'] as List)
                ?LyricsAlternative.fromJson(entry),
            ]
          : const [],
      songwriters: lyricsData['songwriters'] is List
          ? [
              for (final s in lyricsData['songwriters'] as List)
                if (s is String && s.trim().isNotEmpty) s.trim(),
            ]
          : const [],
      lines:
          (lyricsData['lines'] as List<dynamic>?)
              ?.map(
                (e) => LyricLine.fromJson(
                  e is Map<String, dynamic>
                      ? e
                      : Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList() ??
          const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'syncType': syncType,
    'language': language,
    'provider': provider.name,
    if (translationProvider != null)
      'translationProvider': translationProvider!.name,
    'lines': lines.map((l) => l.toJson()).toList(),
    'alternatives': alternatives.map((a) => a.toJson()).toList(),
    if (songwriters.isNotEmpty) 'songwriters': songwriters,
  };
}

import 'dart:convert';

import '../../core/rust_core.dart';
import '../../models/lyrics.dart';
import '../../src/rust/api/lyrics.dart' as rust;
import 'lrc_parser.dart';
import 'lyric_script.dart';

/// Converter for rich synced lyrics DTOs plus pure Dart fallback parsers (a
/// fallback for unit tests when the Rust core isn't loaded).
class RichLyricsMapper {
  RichLyricsMapper._();

  /// Hard limit on TTML input (4 MiB), kept in sync with Rust `ttml.rs`.
  static const int maxTtmlBytes = 4 * 1024 * 1024;

  static final RegExp creditPattern = RegExp(
    r'^\s*(作词|作曲|编曲|編曲|制作人?|词|曲|填词|谱曲|词曲|作詞|詞|詞曲|混音|母带|录音|监制|和声|Lyrics?(?: by)?|Lyricist|Composer|Composed(?: by)?|Arranger|Producer|Produced(?: by)?|Written by|Songwriters?|Words(?: by)?|Music(?: by)?|Mix(?:ing|ed)?(?: by)?|Master(?:ing|ed)?(?: by)?|Record(?:ing|ed)?(?: by)?|Arrange(?:d|ment)?(?: by)?|Programming)\s*[:：]',
    caseSensitive: false,
  );

  static bool isCreditLine(String words) => creditPattern.hasMatch(words);

  static LyricAlignment mapAlignment(rust.RichLyricAlignmentDto dto) =>
      switch (dto) {
        rust.RichLyricAlignmentDto.start => LyricAlignment.start,
        rust.RichLyricAlignmentDto.end => LyricAlignment.end,
        rust.RichLyricAlignmentDto.full => LyricAlignment.full,
      };

  static LyricWord mapWord(rust.RichLyricWordDto dto) {
    final start = dto.startTimeMs.toInt();
    final end = dto.endTimeMs.toInt();
    return LyricWord(
      startTimeMs: start,
      endTimeMs: end < start ? start : end,
      text: dto.text,
      pronunciation: dto.pronunciation,
      isWhitespace: dto.isWhitespace,
    );
  }

  static LyricLine mapLine(rust.RichLyricLineDto dto) => LyricLine(
    startTimeMs: dto.startTimeMs.toInt(),
    endTimeMs: dto.endTimeMs?.toInt(),
    words: dto.words,
    translation: dto.translation,
    pronunciation: dto.pronunciation,
    wordTimings: [for (final w in dto.wordTimings) mapWord(w)],
    backgroundWords: [for (final w in dto.backgroundWords) mapWord(w)],
    backgroundText: dto.backgroundText,
    backgroundTranslation: dto.backgroundTranslation,
    backgroundPronunciation: dto.backgroundPronunciation,
    agentId: dto.agentId,
    alignment: mapAlignment(dto.alignment),
  );

  /// Converts a Rust [rust.RichLyricsDto] into the unified [SpotifyLyrics]
  /// model.
  ///
  /// When [stripEarlyCredits] is true, production credit lines within the
  /// first 30 seconds are removed (songwriter credits already extracted into
  /// [SpotifyLyrics.songwriters] are kept).
  static SpotifyLyrics? fromDto(
    rust.RichLyricsDto dto, {
    required LyricsProvider provider,
    LyricsProvider? translationProvider,
    bool stripEarlyCredits = false,
    int minNonEmptyLines = 0,
  }) {
    final mapped = <LyricLine>[];
    for (final raw in dto.lines) {
      final line = mapLine(raw);
      if (stripEarlyCredits &&
          line.startTimeMs <= 30000 &&
          isCreditLine(line.words)) {
        continue;
      }
      mapped.add(line);
    }
    final nonEmptyCount = mapped.where((l) => l.words.trim().isNotEmpty).length;
    if (mapped.isEmpty || nonEmptyCount < minNonEmptyLines) {
      return null;
    }
    final hasWords = mapped.any((l) => l.hasWordTimings);
    final syncType = hasWords
        ? 'SYLLABLE_SYNCED'
        : dto.syncType == 'UNSYNCED'
        ? 'UNSYNCED'
        : 'LINE_SYNCED';
    final hasTranslation = mapped.any((l) => l.translation.trim().isNotEmpty);
    return SpotifyLyrics(
      syncType: syncType,
      language: dto.language.isEmpty ? 'und' : dto.language,
      provider: provider,
      translationProvider: hasTranslation
          ? (translationProvider ?? provider)
          : null,
      songwriters: List.unmodifiable(
        dto.songwriters.map((s) => s.trim()).where((s) => s.isNotEmpty),
      ),
      lines: List.unmodifiable(mapped),
    );
  }

  /// Parses TTML: prefers Rust `parseTtmlLyrics`, with a pure Dart fallback
  /// when Rust isn't ready.
  static SpotifyLyrics? parseTtml(
    String xml, {
    LyricsProvider provider = LyricsProvider.amllTtml,
  }) {
    if (xml.trim().isEmpty || utf8.encode(xml).length > maxTtmlBytes) {
      return null;
    }
    if (RustCore.ready) {
      try {
        final dto = rust.parseTtmlLyrics(xml: xml);
        return fromDto(dto, provider: provider);
      } catch (_) {
        return null;
      }
    }
    return parseTtmlDart(xml, provider: provider);
  }

  /// Parses NetEase YRC: prefers Rust `parseYrcLyrics`, with a pure Dart
  /// fallback when Rust isn't ready.
  static SpotifyLyrics? parseYrc(
    String yrcText, {
    String? translationLrc,
    String? romaLrc,
    LyricsProvider provider = LyricsProvider.netease,
    bool stripEarlyCredits = true,
    int minNonEmptyLines = 0,
  }) {
    if (yrcText.trim().isEmpty) return null;
    if (RustCore.ready) {
      try {
        final dto = rust.parseYrcLyrics(
          yrcText: yrcText,
          translationLrc: translationLrc,
          romaLrc: romaLrc,
        );
        return fromDto(
          dto,
          provider: provider,
          stripEarlyCredits: stripEarlyCredits,
          minNonEmptyLines: minNonEmptyLines,
        );
      } catch (_) {
        // Fall back to the pure Dart implementation
      }
    }
    return parseYrcDart(
      yrcText,
      translationLrc: translationLrc,
      romaLrc: romaLrc,
      provider: provider,
      stripEarlyCredits: stripEarlyCredits,
      minNonEmptyLines: minNonEmptyLines,
    );
  }

  // ---------------------------------------------------------------------------
  // Pure Dart fallback parsers (same semantics as the Rust side, for pure Dart
  // unit tests)
  // ---------------------------------------------------------------------------

  static final RegExp _lineTag = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');
  static final RegExp _inlineWordTag = RegExp(r'<(\d+):(\d+(?:\.\d+)?)>');

  static int _parseTagMs(RegExpMatch m) =>
      int.parse(m.group(1)!) * 60000 +
      (double.parse(m.group(2)!) * 1000).round();

  static String _inferLangCode(List<LyricLine> lines) {
    final text = lines
        .map((l) => l.words.trim())
        .where((s) => s.isNotEmpty)
        .join('\n');
    return switch (lyricLang(text)) {
      LyricLang.zh => 'zh',
      LyricLang.ja => 'ja',
      LyricLang.ko => 'ko',
      _ => 'und',
    };
  }

  /// Pure Dart enhanced LRC parser (supports inline `<mm:ss.xx>` word tags and
  /// trailing closing timestamps).
  static SpotifyLyrics parseEnhancedLrcDart(
    String lrc, {
    LyricsProvider provider = LyricsProvider.lrclib,
  }) {
    if (lrc.isEmpty) {
      return SpotifyLyrics(syncType: 'UNSYNCED', provider: provider);
    }

    final rawLines =
        <
          ({
            int startTimeMs,
            int? explicitEndMs,
            String words,
            List<LyricWord> wordTimings,
            bool hasTrailingOpenWord,
          })
        >[];

    for (final raw in lrc.split('\n')) {
      final line = raw.replaceAll('\r', '');
      final tags = _lineTag.allMatches(line).toList();
      if (tags.isEmpty) continue;
      final lineTimes = [for (final t in tags) _parseTagMs(t)];
      final body = line.replaceAll(_lineTag, '');

      final inlineTags = _inlineWordTag.allMatches(body).toList();
      if (inlineTags.isEmpty) {
        final text = body.trim();
        for (final ms in lineTimes) {
          rawLines.add((
            startTimeMs: ms,
            explicitEndMs: null,
            words: text,
            wordTimings: const [],
            hasTrailingOpenWord: false,
          ));
        }
        continue;
      }

      final baseLineMs = lineTimes.first;
      final baseWords = <LyricWord>[];
      final leading = body.substring(0, inlineTags.first.start);
      if (leading.trim().isNotEmpty) {
        final trimmedLead = leading.trimLeft();
        final firstMs = _parseTagMs(inlineTags.first);
        baseWords.add(
          LyricWord(
            startTimeMs: baseLineMs,
            endTimeMs: firstMs < baseLineMs ? baseLineMs : firstMs,
            text: trimmedLead,
            isWhitespace: trimmedLead.trim().isEmpty,
          ),
        );
      }

      int? explicitEndMs;
      var hasTrailingOpenWord = false;

      for (var i = 0; i < inlineTags.length; i++) {
        final tag = inlineTags[i];
        final wStart = _parseTagMs(tag);
        final nextStart = i + 1 < inlineTags.length
            ? inlineTags[i + 1].start
            : body.length;
        final seg = body.substring(tag.end, nextStart);
        final isLast = i + 1 == inlineTags.length;

        if (isLast && seg.trim().isEmpty) {
          explicitEndMs = wStart;
          if (baseWords.isNotEmpty) {
            final prev = baseWords.last;
            baseWords[baseWords.length - 1] = prev.copyWith(
              endTimeMs: wStart < prev.startTimeMs ? prev.startTimeMs : wStart,
            );
          }
          continue;
        }
        if (seg.isEmpty) continue;
        int wEnd;
        if (i + 1 < inlineTags.length) {
          final nextMs = _parseTagMs(inlineTags[i + 1]);
          wEnd = nextMs < wStart ? wStart : nextMs;
        } else {
          hasTrailingOpenWord = true;
          wEnd = wStart;
        }
        baseWords.add(
          LyricWord(
            startTimeMs: wStart,
            endTimeMs: wEnd,
            text: seg,
            isWhitespace: seg.trim().isEmpty,
          ),
        );
      }

      final plain = baseWords.map((w) => w.text).join().trim();
      for (final tagMs in lineTimes) {
        final delta = tagMs - baseLineMs;
        final shiftedWords = [
          for (final w in baseWords)
            LyricWord(
              startTimeMs: (w.startTimeMs + delta).clamp(0, 1 << 30),
              endTimeMs: (w.endTimeMs + delta).clamp(0, 1 << 30),
              text: w.text,
              isWhitespace: w.isWhitespace,
            ),
        ];
        final shiftedEnd = explicitEndMs == null
            ? null
            : (explicitEndMs + delta < tagMs ? tagMs : explicitEndMs + delta);
        rawLines.add((
          startTimeMs: tagMs,
          explicitEndMs: shiftedEnd,
          words: plain,
          wordTimings: shiftedWords,
          hasTrailingOpenWord: hasTrailingOpenWord,
        ));
      }
    }

    final indexed = rawLines.indexed.toList()
      ..sort((a, b) {
        final c = a.$2.startTimeMs.compareTo(b.$2.startTimeMs);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    final sorted = [for (final (_, r) in indexed) r];

    final lines = <LyricLine>[];
    for (var i = 0; i < sorted.length; i++) {
      final r = sorted[i];
      var words = r.wordTimings;
      if (r.hasTrailingOpenWord && words.isNotEmpty) {
        final last = words.last;
        final nextStart = i + 1 < sorted.length
            ? sorted[i + 1].startTimeMs
            : null;
        final fallbackEnd = nextStart != null && nextStart > last.startTimeMs
            ? (nextStart < last.startTimeMs + 3000
                  ? nextStart
                  : last.startTimeMs + 3000)
            : last.startTimeMs + 500;
        words = [
          ...words.sublist(0, words.length - 1),
          last.copyWith(endTimeMs: fallbackEnd),
        ];
      }
      lines.add(
        LyricLine(
          startTimeMs: r.startTimeMs,
          endTimeMs: r.explicitEndMs,
          words: r.words,
          wordTimings: List.unmodifiable(words),
        ),
      );
    }

    final hasWords = lines.any((l) => l.hasWordTimings);
    return SpotifyLyrics(
      syncType: hasWords
          ? 'SYLLABLE_SYNCED'
          : lines.isNotEmpty
          ? 'LINE_SYNCED'
          : 'UNSYNCED',
      language: _inferLangCode(lines),
      provider: provider,
      lines: List.unmodifiable(lines),
    );
  }

  static final RegExp _yrcLineHeader = RegExp(r'^\[(\d+),(\d+)\]');
  static final RegExp _yrcWordTag = RegExp(r'\((\d+),(\d+)(?:,\d+)?\)');
  static final RegExp _songwriterLabel = RegExp(
    r'^\s*(作词|作曲|词|曲|填词|谱曲|词曲|作詞|詞|詞曲|lyrics?|lyricist|composer|written by|songwriters?|words(?: by)?|music(?: by)?)\s*[:：]\s*(.+)$',
    caseSensitive: false,
  );

  static void _extractSongwriters(String line, List<String> out) {
    final m = _songwriterLabel.firstMatch(line.trim());
    if (m == null) return;
    for (final part in m.group(2)!.split(RegExp(r'[/、,，&;；]'))) {
      final clean = part.trim();
      if (clean.isNotEmpty && !out.contains(clean)) {
        out.add(clean);
      }
    }
  }

  static void _alignAuxLrc(
    List<LyricLine> lines,
    String? auxLrc,
    LyricLine Function(LyricLine line, String text) apply,
  ) {
    if (auxLrc == null || auxLrc.trim().isEmpty || lines.isEmpty) return;
    final auxLines = LrcParser.parse(auxLrc);
    if (auxLines.isEmpty) return;
    final claimed = List<bool>.filled(lines.length, false);
    for (final aux in auxLines) {
      final text = aux.words.trim();
      if (text.isEmpty || text == '//') continue;
      int? bestIdx;
      var bestDiff = 501;
      for (var i = 0; i < lines.length; i++) {
        if (claimed[i]) continue;
        final diff = (lines[i].startTimeMs - aux.startTimeMs).abs();
        if (diff <= 500 && diff < bestDiff) {
          bestDiff = diff;
          bestIdx = i;
          if (diff == 0) break;
        }
      }
      if (bestIdx != null) {
        claimed[bestIdx] = true;
        lines[bestIdx] = apply(lines[bestIdx], text);
      }
    }
  }

  /// Pure Dart YRC fallback parser (parses JSON credits,
  /// `[start,dur](wStart,wDur,0)词` and aligns translation/romanization).
  static SpotifyLyrics? parseYrcDart(
    String yrcText, {
    String? translationLrc,
    String? romaLrc,
    LyricsProvider provider = LyricsProvider.netease,
    bool stripEarlyCredits = true,
    int minNonEmptyLines = 0,
  }) {
    final lines = <LyricLine>[];
    final songwriters = <String>[];

    for (final raw in yrcText.split('\n')) {
      final trimmed = raw.replaceAll('\r', '').trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
        try {
          final obj = jsonDecode(trimmed);
          if (obj is Map && obj['c'] is List) {
            final text = [
              for (final item in obj['c'] as List)
                if (item is Map && item['tx'] is String) item['tx'] as String,
            ].join();
            _extractSongwriters(text, songwriters);
            continue;
          }
        } catch (_) {}
      }
      final header = _yrcLineHeader.firstMatch(trimmed);
      if (header == null) continue;
      final lineStart = int.parse(header.group(1)!);
      final lineDur = int.parse(header.group(2)!);
      final rest = trimmed.substring(header.end);
      final tags = _yrcWordTag.allMatches(rest).toList();

      final wordTimings = <LyricWord>[];
      if (tags.isNotEmpty && tags.first.start > 0) {
        final prefix = rest.substring(0, tags.first.start);
        if (prefix.trim().isNotEmpty) {
          final firstStart = int.parse(tags.first.group(1)!);
          wordTimings.add(
            LyricWord(
              startTimeMs: lineStart,
              endTimeMs: firstStart < lineStart ? lineStart : firstStart,
              text: prefix,
              isWhitespace: prefix.trim().isEmpty,
            ),
          );
        }
      }
      for (var i = 0; i < tags.length; i++) {
        final t = tags[i];
        final wStart = int.parse(t.group(1)!);
        final wDur = int.parse(t.group(2)!);
        final nextStart = i + 1 < tags.length ? tags[i + 1].start : rest.length;
        final text = rest.substring(t.end, nextStart);
        if (text.isEmpty) continue;
        wordTimings.add(
          LyricWord(
            startTimeMs: wStart,
            endTimeMs: wStart + wDur,
            text: text,
            isWhitespace: text.trim().isEmpty,
          ),
        );
      }
      final fullText = wordTimings.isNotEmpty
          ? wordTimings.map((w) => w.text).join().trim()
          : rest.trim();
      var endTimeMs = lineStart + lineDur;
      for (final w in wordTimings) {
        if (w.endTimeMs > endTimeMs) endTimeMs = w.endTimeMs;
      }
      lines.add(
        LyricLine(
          startTimeMs: lineStart,
          endTimeMs: endTimeMs,
          words: fullText,
          wordTimings: List.unmodifiable(wordTimings),
        ),
      );
    }

    if (lines.isEmpty) {
      final fallback = parseEnhancedLrcDart(yrcText, provider: provider);
      final mutable = [...fallback.lines];
      _alignAuxLrc(
        mutable,
        translationLrc,
        (l, t) => l.copyWith(translation: t),
      );
      _alignAuxLrc(mutable, romaLrc, (l, r) => l.copyWith(pronunciation: r));
      final filtered = stripEarlyCredits
          ? [
              for (final l in mutable)
                if (!(l.startTimeMs <= 30000 && isCreditLine(l.words))) l,
            ]
          : mutable;
      if (filtered.where((l) => l.words.trim().isNotEmpty).length <
          minNonEmptyLines) {
        return null;
      }
      final hasTrans = filtered.any((l) => l.translation.trim().isNotEmpty);
      return SpotifyLyrics(
        syncType: fallback.syncType,
        language: fallback.language,
        provider: provider,
        translationProvider: hasTrans ? provider : null,
        songwriters: List.unmodifiable(songwriters),
        lines: List.unmodifiable(filtered),
      );
    }

    lines.sort((a, b) => a.startTimeMs.compareTo(b.startTimeMs));
    _alignAuxLrc(lines, translationLrc, (l, t) => l.copyWith(translation: t));
    _alignAuxLrc(lines, romaLrc, (l, r) => l.copyWith(pronunciation: r));

    final filtered = stripEarlyCredits
        ? [
            for (final l in lines)
              if (!(l.startTimeMs <= 30000 && isCreditLine(l.words))) l,
          ]
        : lines;
    if (filtered.where((l) => l.words.trim().isNotEmpty).length <
        minNonEmptyLines) {
      return null;
    }
    final hasWords = filtered.any((l) => l.hasWordTimings);
    final hasTrans = filtered.any((l) => l.translation.trim().isNotEmpty);
    return SpotifyLyrics(
      syncType: hasWords ? 'SYLLABLE_SYNCED' : 'LINE_SYNCED',
      language: _inferLangCode(filtered),
      provider: provider,
      translationProvider: hasTrans ? provider : null,
      songwriters: List.unmodifiable(songwriters),
      lines: List.unmodifiable(filtered),
    );
  }

  /// Pure Dart TTML fallback parser (for pure Dart test environments when the
  /// Rust core isn't initialized).
  static SpotifyLyrics? parseTtmlDart(
    String xml, {
    LyricsProvider provider = LyricsProvider.amllTtml,
  }) {
    final clean = xml.startsWith('\uFEFF')
        ? xml.substring(1).trim()
        : xml.trim();
    if (clean.isEmpty ||
        utf8.encode(clean).length > maxTtmlBytes ||
        clean.contains('<!DOCTYPE') ||
        clean.contains('<!ENTITY') ||
        !clean.contains('<tt')) {
      return null;
    }

    int? parseTimeMs(String? raw) {
      if (raw == null) return null;
      final s = raw.trim();
      if (s.isEmpty || s.startsWith('-')) return null;
      if (s.endsWith('ms')) {
        final v = double.tryParse(s.substring(0, s.length - 2).trim());
        return v == null || !v.isFinite || v < 0 ? null : v.round();
      }
      if (s.endsWith('s')) {
        final v = double.tryParse(s.substring(0, s.length - 1).trim());
        return v == null || !v.isFinite || v < 0 ? null : (v * 1000).round();
      }
      if (s.endsWith('m')) {
        final v = double.tryParse(s.substring(0, s.length - 1).trim());
        return v == null || !v.isFinite || v < 0 ? null : (v * 60000).round();
      }
      if (s.endsWith('h')) {
        final v = double.tryParse(s.substring(0, s.length - 1).trim());
        return v == null || !v.isFinite || v < 0 ? null : (v * 3600000).round();
      }
      if (s.contains(':')) {
        final parts = s.split(':');
        if (parts.length == 2) {
          final m = int.tryParse(parts[0]);
          final sec = double.tryParse(parts[1]);
          if (m == null || sec == null || m < 0 || sec < 0) return null;
          return m * 60000 + (sec * 1000).round();
        }
        if (parts.length == 3) {
          final h = int.tryParse(parts[0]);
          final m = int.tryParse(parts[1]);
          final sec = double.tryParse(parts[2]);
          if (h == null ||
              m == null ||
              sec == null ||
              h < 0 ||
              m < 0 ||
              sec < 0) {
            return null;
          }
          return h * 3600000 + m * 60000 + (sec * 1000).round();
        }
        return null;
      }
      final bare = double.tryParse(s);
      return bare == null || !bare.isFinite || bare < 0
          ? null
          : (bare * 1000).round();
    }

    String unescape(String text) => text
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');

    String? attrOf(String attrs, String localName) {
      final m = RegExp(
        '(?:^|\\s)(?:[\\w-]+:)?$localName\\s*=\\s*"([^"]*)"',
      ).firstMatch(attrs);
      return m == null ? null : unescape(m.group(1)!);
    }

    String stripTags(String html) => unescape(
      html.replaceAll(RegExp(r'<[^>]+>'), ''),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();

    String stripOuterParens(String s) {
      final t = s.trim();
      if (t.length < 2) return t;
      final open = t[0];
      final close = open == '('
          ? ')'
          : open == '（'
          ? '）'
          : null;
      if (close == null || t[t.length - 1] != close) return t;
      var depth = 0;
      for (var i = 0; i < t.length; i++) {
        if (t[i] == open) {
          depth++;
        } else if (t[i] == close) {
          depth--;
          if (depth == 0 && i < t.length - 1) return t;
        }
      }
      return depth == 0 ? t.substring(1, t.length - 1).trim() : t;
    }

    final ttHeader = RegExp(r'<tt\b([^>]*)>', dotAll: true).firstMatch(clean);
    if (ttHeader == null) return null;
    final rawLang = attrOf(ttHeader.group(1)!, 'lang')?.trim() ?? '';

    final agents = <String, String>{};
    for (final m in RegExp(
      r'<(?:[\w-]+:)?agent\b([^>]*)/?>',
      dotAll: true,
    ).allMatches(clean)) {
      final attrs = m.group(1)!;
      final id = attrOf(attrs, 'id');
      if (id != null && id.isNotEmpty) {
        agents[id] = (attrOf(attrs, 'type') ?? 'person').toLowerCase();
      }
    }

    final songwriters = <String>[];
    for (final m in RegExp(
      r'<(?:[\w-]+:)?songwriter\b[^>]*>(.*?)</(?:[\w-]+:)?songwriter>',
      dotAll: true,
    ).allMatches(clean)) {
      final name = stripTags(m.group(1)!);
      if (name.isNotEmpty && !songwriters.contains(name)) {
        songwriters.add(name);
      }
    }

    final bodyMatch = RegExp(
      r'<body\b[^>]*>(.*?)</body>',
      dotAll: true,
    ).firstMatch(clean);
    final body = bodyMatch?.group(1) ?? clean;

    final rawLines = <LyricLine>[];
    for (final pm in RegExp(
      r'<p\b([^>]*)>(.*?)</p>',
      dotAll: true,
    ).allMatches(body)) {
      final pAttrs = pm.group(1)!;
      final inner = pm.group(2)!;
      final pBegin = parseTimeMs(attrOf(pAttrs, 'begin'));
      final pEnd = parseTimeMs(attrOf(pAttrs, 'end'));
      final agentId = attrOf(pAttrs, 'agent')?.trim();

      var translation = '';
      var pronunciation = '';
      var bgText = '';
      final bgWords = <LyricWord>[];
      var bgTranslation = '';
      var bgPronunciation = '';

      // Find and strip nested, balanced <span ...>...</span> elements
      // (correctly handles child spans nested inside x-bg)
      List<({int start, int end, String attrs, String content})>
      findTopLevelSpans(String src) {
        final out = <({int start, int end, String attrs, String content})>[];
        final tagRe = RegExp(r'<(/?)span\b([^>]*)>', dotAll: true);
        var depth = 0;
        var spanStart = -1;
        var contentStart = -1;
        var spanAttrs = '';
        for (final m in tagRe.allMatches(src)) {
          final closing = m.group(1) == '/';
          final attrs = m.group(2)!;
          final selfClosing = !closing && attrs.trimRight().endsWith('/');
          if (closing) {
            if (depth > 0) {
              depth--;
              if (depth == 0 && spanStart >= 0) {
                out.add((
                  start: spanStart,
                  end: m.end,
                  attrs: spanAttrs,
                  content: src.substring(contentStart, m.start),
                ));
                spanStart = -1;
              }
            }
          } else if (selfClosing) {
            if (depth == 0) {
              out.add((start: m.start, end: m.end, attrs: attrs, content: ''));
            }
          } else {
            if (depth == 0) {
              spanStart = m.start;
              contentStart = m.end;
              spanAttrs = attrs;
            }
            depth++;
          }
        }
        return out;
      }

      final topSpans = findTopLevelSpans(inner);
      final mainSpans =
          <({int start, int end, String attrs, String content})>[];
      final removeRanges = <({int start, int end})>[];

      for (final sp in topSpans) {
        final role = attrOf(sp.attrs, 'role');
        if (role == 'x-translation') {
          if (translation.isEmpty) translation = stripTags(sp.content);
          removeRanges.add((start: sp.start, end: sp.end));
        } else if (role == 'x-roman') {
          if (pronunciation.isEmpty) pronunciation = stripTags(sp.content);
          removeRanges.add((start: sp.start, end: sp.end));
        } else if (role == 'x-bg') {
          removeRanges.add((start: sp.start, end: sp.end));
          final bgChildren = findTopLevelSpans(sp.content);
          final bgRemove = <({int start, int end})>[];
          for (final child in bgChildren) {
            final cRole = attrOf(child.attrs, 'role');
            if (cRole == 'x-translation') {
              if (bgTranslation.isEmpty) {
                bgTranslation = stripOuterParens(stripTags(child.content));
              }
              bgRemove.add((start: child.start, end: child.end));
              continue;
            }
            if (cRole == 'x-roman') {
              if (bgPronunciation.isEmpty) {
                bgPronunciation = stripOuterParens(stripTags(child.content));
              }
              bgRemove.add((start: child.start, end: child.end));
              continue;
            }
            final b = parseTimeMs(attrOf(child.attrs, 'begin'));
            final e = parseTimeMs(attrOf(child.attrs, 'end'));
            final txt = unescape(
              child.content.replaceAll(RegExp(r'<[^>]+>'), ''),
            );
            if (b != null && e != null && txt.isNotEmpty) {
              bgWords.add(
                LyricWord(
                  startTimeMs: b,
                  endTimeMs: e < b ? b : e,
                  text: txt,
                  isWhitespace: txt.trim().isEmpty,
                ),
              );
            }
          }
          var bgRaw = sp.content;
          for (final r in bgRemove.reversed) {
            bgRaw = bgRaw.replaceRange(r.start, r.end, '');
          }
          final cleanBg = stripOuterParens(stripTags(bgRaw));
          if (cleanBg.isNotEmpty) {
            bgText = bgText.isEmpty ? cleanBg : '$bgText $cleanBg';
          }
        } else {
          mainSpans.add(sp);
        }
      }

      // Extract the lead vocal's per-word <span>s (keeping whitespace between
      // spans)
      final wordTimings = <LyricWord>[];
      for (var i = 0; i < mainSpans.length; i++) {
        final sm = mainSpans[i];
        final b = parseTimeMs(attrOf(sm.attrs, 'begin'));
        final e = parseTimeMs(attrOf(sm.attrs, 'end'));
        if (b == null || e == null) continue;
        if (wordTimings.isNotEmpty && i > 0) {
          final gap = unescape(inner.substring(mainSpans[i - 1].end, sm.start));
          if (gap.isNotEmpty && gap.trim().isEmpty) {
            final prevEnd = wordTimings.last.endTimeMs;
            wordTimings.add(
              LyricWord(
                startTimeMs: prevEnd,
                endTimeMs: b < prevEnd ? prevEnd : b,
                text: ' ',
                isWhitespace: true,
              ),
            );
          }
        }
        final text = unescape(sm.content.replaceAll(RegExp(r'<[^>]+>'), ''));
        if (text.isNotEmpty) {
          wordTimings.add(
            LyricWord(
              startTimeMs: b,
              endTimeMs: e < b ? b : e,
              text: text,
              isWhitespace: text.trim().isEmpty,
            ),
          );
        }
      }

      var plainInner = inner;
      for (final r in removeRanges.reversed) {
        plainInner = plainInner.replaceRange(r.start, r.end, '');
      }
      final mainText = wordTimings.isNotEmpty
          ? wordTimings.map((w) => w.text).join().trim()
          : stripTags(plainInner);
      if (mainText.isEmpty && bgText.isEmpty) continue;

      final startMs =
          pBegin ??
          (wordTimings.isNotEmpty
              ? wordTimings.first.startTimeMs
              : bgWords.isNotEmpty
              ? bgWords.first.startTimeMs
              : 0);
      int? endMs = pEnd;
      if (endMs == null && wordTimings.isNotEmpty) {
        endMs = wordTimings
            .map((w) => w.endTimeMs)
            .reduce((a, b) => a > b ? a : b);
      }

      rawLines.add(
        LyricLine(
          startTimeMs: startMs,
          endTimeMs: endMs,
          words: mainText,
          translation: translation,
          pronunciation: pronunciation,
          wordTimings: List.unmodifiable(wordTimings),
          backgroundWords: List.unmodifiable(bgWords),
          backgroundText: bgText,
          backgroundTranslation: bgTranslation,
          backgroundPronunciation: bgPronunciation,
          agentId: (agentId == null || agentId.isEmpty) ? null : agentId,
        ),
      );
    }

    if (rawLines.isEmpty) return null;

    // Simplified duet voice alignment (consistent with Apple Music 7.0
    // C4011x.s0)
    final nonGroupAgents = <String>{
      for (final e in agents.entries)
        if (e.value != 'group') e.key,
      for (final l in rawLines)
        if (l.agentId != null && agents[l.agentId] != 'group') l.agentId!,
    };
    final lines = <LyricLine>[];
    if (nonGroupAgents.length > 1) {
      String? prevAgent;
      var prevAlign = LyricAlignment.full;
      var hasEnd = false;
      final provisional = <LyricAlignment>[];
      for (final l in rawLines) {
        final id = l.agentId;
        if (id == null || agents[id] == 'group') {
          provisional.add(LyricAlignment.full);
          continue;
        }
        LyricAlignment align;
        if (prevAlign == LyricAlignment.full) {
          align = agents[id] == 'other'
              ? LyricAlignment.end
              : LyricAlignment.start;
        } else if (prevAgent == id) {
          align = prevAlign;
        } else {
          align = prevAlign == LyricAlignment.start
              ? LyricAlignment.end
              : LyricAlignment.start;
        }
        prevAgent = id;
        prevAlign = align;
        if (align == LyricAlignment.end) hasEnd = true;
        provisional.add(align);
      }
      for (var i = 0; i < rawLines.length; i++) {
        lines.add(
          rawLines[i].copyWith(
            alignment: hasEnd ? provisional[i] : LyricAlignment.full,
          ),
        );
      }
    } else {
      lines.addAll(rawLines);
    }

    lines.sort((a, b) => a.startTimeMs.compareTo(b.startTimeMs));
    final hasWords = lines.any((l) => l.hasWordTimings);
    final hasTrans = lines.any((l) => l.translation.trim().isNotEmpty);
    return SpotifyLyrics(
      syncType: hasWords ? 'SYLLABLE_SYNCED' : 'LINE_SYNCED',
      language: rawLang.isNotEmpty ? rawLang : _inferLangCode(lines),
      provider: provider,
      translationProvider: hasTrans ? provider : null,
      songwriters: List.unmodifiable(songwriters),
      lines: List.unmodifiable(lines),
    );
  }
}

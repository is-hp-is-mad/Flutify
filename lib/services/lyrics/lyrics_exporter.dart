import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/platform/flutify_platform.dart';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../models/lyrics_source.dart';
import '../diagnostics/android_log_storage.dart';
import '../playplay/playplay_native_ffi.dart';

/// Export format for downloaded lyrics files.
enum LyricsExportFormat {
  /// Standard line-synced LRC (`[mm:ss.xx]line`), widely compatible.
  lrc('lrc'),

  /// Enhanced word-synced LRC (`[mm:ss.xx]<mm:ss.xx>word`), falls back to
  /// standard line-synced LRC when a line has no word timings.
  enhancedLrc('lrc'),

  /// Plain text without timestamps.
  txt('txt');

  final String extension;
  const LyricsExportFormat(this.extension);
}

/// Formats and saves [SpotifyLyrics] from any selected [LyricsSource].
class LyricsExporter {
  LyricsExporter._();

  static final RegExp _illegalFileChars = RegExp(r'[\\/:*?"<>|\r\n\t]+');

  /// Formats [ms] as `mm:ss.xx` (centiseconds).
  static String formatTimestamp(int ms) {
    final safe = ms < 0 ? 0 : ms;
    final minutes = safe ~/ 60000;
    final seconds = (safe % 60000) ~/ 1000;
    final centis = (safe % 1000) ~/ 10;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    final xx = centis.toString().padLeft(2, '0');
    return '$mm:$ss.$xx';
  }

  /// Builds a filesystem-safe suggested filename such as
  /// `Artist - Title [amllTtml].lrc`.
  static String suggestedFileName(
    LyricsQuery query, {
    required LyricsExportFormat format,
    LyricsSource? source,
  }) {
    final artist = query.artist.trim();
    final title = query.title.trim();
    final rawBase = [
      if (artist.isNotEmpty) artist,
      if (title.isNotEmpty) title,
    ].join(' - ');
    final safeBase = (rawBase.isEmpty ? query.trackId : rawBase)
        .replaceAll(_illegalFileChars, '_')
        .trim();
    final tag = source == null ? '' : ' [${source.name}]';
    return '$safeBase$tag.${format.extension}';
  }

  /// Serializes [lyrics] into `.lrc` (standard or enhanced word-synced) or
  /// plain `.txt`. Uses pure-Rust `flutify_format_lyrics_json` at runtime,
  /// falling back to Dart only when the native library is unavailable (tests).
  static String format(
    SpotifyLyrics lyrics, {
    required LyricsQuery query,
    required LyricsExportFormat format,
    bool includeTranslation = true,
    bool includePronunciation = false,
    String? sourceLabel,
  }) {
    final rustOut = _tryFormatViaRust(
      lyrics,
      query: query,
      format: format,
      includeTranslation: includeTranslation,
      includePronunciation: includePronunciation,
      sourceLabel: sourceLabel,
    );
    if (rustOut != null) return rustOut;
    final buf = StringBuffer();
    final isTxt = format == LyricsExportFormat.txt || !lyrics.isSynced;

    if (!isTxt) {
      if (query.title.trim().isNotEmpty) {
        buf.writeln('[ti:${query.title.trim()}]');
      }
      if (query.artist.trim().isNotEmpty) {
        buf.writeln('[ar:${query.artist.trim()}]');
      }
      if (query.album.trim().isNotEmpty) {
        buf.writeln('[al:${query.album.trim()}]');
      }
      final by = sourceLabel == null || sourceLabel.isEmpty
          ? 'Flutify'
          : 'Flutify ($sourceLabel)';
      buf.writeln('[by:$by]');
      buf.writeln();
    }

    for (final line in lyrics.lines) {
      final words = line.words.trim();
      final trans = includeTranslation ? line.translation.trim() : '';
      final pron = includePronunciation ? line.pronunciation.trim() : '';
      if (words.isEmpty && trans.isEmpty && pron.isEmpty) continue;

      if (isTxt) {
        if (words.isNotEmpty) buf.writeln(words);
        if (pron.isNotEmpty) buf.writeln(pron);
        if (trans.isNotEmpty) buf.writeln(trans);
        continue;
      }

      final ts = '[${formatTimestamp(line.startTimeMs)}]';
      if (format == LyricsExportFormat.enhancedLrc && line.hasWordTimings) {
        final wordBuf = StringBuffer(ts);
        for (final w in line.wordTimings) {
          if (w.isWhitespace) {
            wordBuf.write(w.text);
          } else {
            wordBuf.write('<${formatTimestamp(w.startTimeMs)}>${w.text}');
          }
        }
        buf.writeln(wordBuf.toString());
      } else {
        buf.writeln('$ts$words');
      }
      if (pron.isNotEmpty) {
        buf.writeln('$ts$pron');
      }
      if (trans.isNotEmpty) {
        buf.writeln('$ts$trans');
      }
    }

    return buf.toString().trimRight();
  }

  static String? _tryFormatViaRust(
    SpotifyLyrics lyrics, {
    required LyricsQuery query,
    required LyricsExportFormat format,
    required bool includeTranslation,
    required bool includePronunciation,
    String? sourceLabel,
  }) {
    if (FlutifyPlatform.isTest) return null;
    final payload = jsonEncode({
      'title': query.title,
      'artist': query.artist,
      'album': query.album,
      'source_label': sourceLabel ?? '',
      'format': format.name,
      'is_synced': lyrics.isSynced,
      'include_translation': includeTranslation,
      'include_pronunciation': includePronunciation,
      'lines': [
        for (final line in lyrics.lines)
          {
            'start_ms': line.startTimeMs,
            'words': line.words,
            'translation': line.translation,
            'pronunciation': line.pronunciation,
            'word_timings': [
              for (final w in line.wordTimings)
                {
                  'start_ms': w.startTimeMs,
                  'text': w.text,
                  'is_whitespace': w.isWhitespace,
                },
            ],
          },
      ],
    });
    return PlayPlayNativeFfi.tryFormatLyricsJson(payload);
  }

  /// Saves formatted lyrics [content] to disk.
  ///
  /// On desktop, opens the native save dialog and returns `null` if cancelled.
  /// On mobile, saves into a user-accessible `lyrics` folder and returns the
  /// written path.
  static Future<String?> saveToDisk({
    required String content,
    required String fileName,
    required String extension,
  }) async {
    if (!FlutifyPlatform.isMobile) {
      final location = await getSaveLocation(
        suggestedName: fileName,
        acceptedTypeGroups: [
          XTypeGroup(
            label: extension == 'txt' ? 'Text' : 'LRC Lyrics',
            extensions: [extension],
          ),
        ],
      );
      if (location == null) return null;
      await File(location.path).writeAsString('$content\n', flush: true);
      return location.path;
    }

    final androidInfo = AndroidLogStorage.cachedInfo;
    final candidates = <Directory?>[
      if (Platform.isAndroid &&
          androidInfo != null &&
          androidInfo.hasPermission &&
          androidInfo.publicLogPath.isNotEmpty)
        Directory(p.join(p.dirname(androidInfo.publicLogPath), 'lyrics')),
      await getDownloadsDirectory(),
      if (Platform.isAndroid)
        await getExternalStorageDirectory().then(
          (d) => d == null ? null : Directory(p.join(d.path, 'lyrics')),
        ),
      await getApplicationDocumentsDirectory().then(
        (d) => Directory(p.join(d.path, 'lyrics')),
      ),
    ];

    for (final dir in candidates) {
      if (dir == null) continue;
      try {
        await dir.create(recursive: true);
        final out = File(p.join(dir.path, fileName));
        await out.writeAsString('$content\n', flush: true);
        return out.path;
      } catch (_) {
        // Fall back to the next writable directory.
      }
    }
    throw const FileSystemException('No writable directory for lyrics export');
  }
}

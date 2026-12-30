import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/models/lyrics_source.dart';
import 'package:flutify_app/services/lyrics/lyrics_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const query = LyricsQuery(
    trackId: '4cOdK2wGLETKBW3PvgPWqT',
    title: 'Never Gonna: Give You/Up?',
    artist: 'Rick Astley',
    album: 'Whenever You Need Somebody',
    durationMs: 213000,
  );

  const sampleLyrics = SpotifyLyrics(
    syncType: 'SYLLABLE_SYNCED',
    provider: LyricsProvider.amllTtml,
    lines: [
      LyricLine(
        startTimeMs: 18500,
        endTimeMs: 21000,
        words: 'Never gonna give you up',
        translation: '永远不会放弃你',
        pronunciation: 'ne-ver gon-na give you up',
        wordTimings: [
          LyricWord(startTimeMs: 18500, endTimeMs: 19000, text: 'Never'),
          LyricWord(
            startTimeMs: 19000,
            endTimeMs: 19000,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 19000, endTimeMs: 19600, text: 'gonna'),
        ],
      ),
    ],
  );

  test('suggestedFileName sanitizes illegal characters and appends source', () {
    final name = LyricsExporter.suggestedFileName(
      query,
      format: LyricsExportFormat.lrc,
      source: LyricsSource.amllTtml,
    );
    expect(name, 'Rick Astley - Never Gonna_ Give You_Up_ [amllTtml].lrc');
  });

  test(
    'formats standard LRC with metadata and optional translation/pronunciation',
    () {
      final lrc = LyricsExporter.format(
        sampleLyrics,
        query: query,
        format: LyricsExportFormat.lrc,
        includeTranslation: true,
        includePronunciation: true,
        sourceLabel: 'AMLL',
      );
      expect(lrc, contains('[ti:Never Gonna: Give You/Up?]'));
      expect(lrc, contains('[ar:Rick Astley]'));
      expect(lrc, contains('[by:Flutify (AMLL)]'));
      expect(lrc, contains('[00:18.50]Never gonna give you up'));
      expect(lrc, contains('[00:18.50]ne-ver gon-na give you up'));
      expect(lrc, contains('[00:18.50]永远不会放弃你'));
    },
  );

  test('formats enhanced word-synced LRC with inline timestamps', () {
    final enhanced = LyricsExporter.format(
      sampleLyrics,
      query: query,
      format: LyricsExportFormat.enhancedLrc,
      includeTranslation: false,
    );
    expect(enhanced, contains('[00:18.50]<00:18.50>Never <00:19.00>gonna'));
    expect(enhanced, isNot(contains('永远不会放弃你')));
  });

  test('formats plain TXT without timestamps', () {
    final txt = LyricsExporter.format(
      sampleLyrics,
      query: query,
      format: LyricsExportFormat.txt,
      includeTranslation: true,
    );
    expect(txt, 'Never gonna give you up\n永远不会放弃你');
  });
}

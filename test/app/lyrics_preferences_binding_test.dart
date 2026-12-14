import 'package:flutify_app/app/wiring/lyrics_preferences_binding.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const richOff = AppPreferences(richLyricsEnabled: false);
  const richOn = AppPreferences(richLyricsEnabled: true);

  bool reResolve(AppPreferences from, AppPreferences to) =>
      LyricsPreferenceSnapshot.of(
        to,
      ).requiresReResolveSince(LyricsPreferenceSnapshot.of(from));

  group('LyricsPreferenceSnapshot.requiresReResolveSince', () {
    test('no change keeps resolved lyrics', () {
      expect(reResolve(richOn, richOn), isFalse);
      expect(reResolve(richOff, richOff), isFalse);
    });

    test('toggling rich lyrics re-resolves both ways', () {
      expect(reResolve(richOff, richOn), isTrue);
      expect(reResolve(richOn, richOff), isTrue);
    });

    test('bilingual only re-resolves when turned on', () {
      final on = richOn.copyWith(lyricsBilingual: true);
      final off = richOn.copyWith(lyricsBilingual: false);
      expect(reResolve(off, on), isTrue);
      expect(reResolve(on, off), isFalse);
    });

    test('rich-only options are ignored while rich lyrics are off', () {
      expect(
        reResolve(
          richOff.copyWith(lyricsPreferRich: false),
          richOff.copyWith(lyricsPreferRich: true),
        ),
        isFalse,
      );
      expect(
        reResolve(
          richOff.copyWith(lyricsAutoPronunciation: false),
          richOff.copyWith(lyricsAutoPronunciation: true),
        ),
        isFalse,
      );
      expect(
        reResolve(
          richOff.copyWith(amllMirrorUrl: 'https://a.example'),
          richOff.copyWith(amllMirrorUrl: 'https://b.example'),
        ),
        isFalse,
      );
    });

    test('rich-only options re-resolve while rich lyrics are on', () {
      expect(
        reResolve(
          richOn.copyWith(lyricsPreferRich: true),
          richOn.copyWith(lyricsPreferRich: false),
        ),
        isTrue,
      );
      expect(
        reResolve(
          richOn.copyWith(lyricsAutoPronunciation: false),
          richOn.copyWith(lyricsAutoPronunciation: true),
        ),
        isTrue,
      );
      expect(
        reResolve(
          richOn.copyWith(lyricsAutoPronunciation: true),
          richOn.copyWith(lyricsAutoPronunciation: false),
        ),
        isFalse,
      );
      expect(
        reResolve(
          richOn.copyWith(amllMirrorUrl: 'https://a.example'),
          richOn.copyWith(amllMirrorUrl: 'https://b.example'),
        ),
        isTrue,
      );
    });

    test('fallback and source order changes re-resolve', () {
      expect(
        reResolve(
          richOn.copyWith(lyricsFallback: true),
          richOn.copyWith(lyricsFallback: false),
        ),
        isTrue,
      );
      final reversed = richOn.lyricsSourceOrder.reversed.toList();
      expect(
        reResolve(richOn, richOn.copyWith(lyricsSourceOrder: reversed)),
        isTrue,
      );
      expect(
        reResolve(
          richOn,
          richOn.copyWith(lyricsSourceOrder: List.of(richOn.lyricsSourceOrder)),
        ),
        isFalse,
      );
    });
  });

  test('cacheTtlChangedSince tracks only the cache lifetime', () {
    final a = LyricsPreferenceSnapshot.of(
      richOn.copyWith(lyricsCacheTtlDays: 7),
    );
    final b = LyricsPreferenceSnapshot.of(
      richOn.copyWith(lyricsCacheTtlDays: 30),
    );
    expect(b.cacheTtlChangedSince(a), isTrue);
    expect(a.cacheTtlChangedSince(a), isFalse);
    expect(b.requiresReResolveSince(a), isFalse);
  });
}

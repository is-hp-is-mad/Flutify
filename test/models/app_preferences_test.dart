import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/playback_state.dart' show SpotifyRepeatMode;
import 'package:flutify_app/models/proxy_mode.dart';
import 'package:flutter_test/flutter_test.dart';

/// Preference serialization: round trips are stable; bad data /
/// out-of-range values fall back or are clamped, never breaking startup.
void main() {
  test('encode / decode round-trips every field', () {
    const prefs = AppPreferences(
      language: AppLanguage.en,
      lyricsScale: 1.2,
      lyricsAlign: LyricsAlign.center,
      startPage: StartPage.last,
      defaultRepeatMode: SpotifyRepeatMode.track,
      rememberWindow: false,
      connectEnabled: false,
      remoteLyricsLeadMs: -300,
      proxyMode: ProxyMode.manual,
      proxyHost: '10.0.0.2',
      proxyPort: 8080,
      proxyUsername: 'alice',
      lyricsFallback: false,
      lyricsAutoTranslate: false,
      lyricsExcludeInterfaceLanguage: false,
      lyricsExcludedLanguages: ['ja', 'fr'],
      canvasEnabled: false,
      lyricsBilingual: true,
      lyricsRhythmBackground: false,
      richLyricsEnabled: true,
      lyricsKaraoke: false,
      lyricsParticles: LyricsParticles(
        density: 85,
        kind: LyricsParticleKind.snow,
      ),
      taskbarLyricsParticles: LyricsParticles(
        density: 40,
        kind: LyricsParticleKind.stars,
      ),
      lyricsPreferRich: false,
      lyricsAutoPronunciation: true,
      amllMirrorUrl: 'https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main',
      lyricsCacheTtlDays: 14,
      taskbarLyrics: true,
      taskbarLyricsColor: TaskbarLyricsColor.custom,
      taskbarLyricsCustomColor: 0xFF336699,
      taskbarLyricsOpacity: 60,
      taskbarLyricsOffset: -12,
      librarySort: LibrarySort.alphabetical,
      playlistTrackSorts: {'p1': 'title', 'p2': 'addedAt:desc'},
    );
    expect(AppPreferences.decode(prefs.encode()), prefs);
  });

  test('taskbar lyrics: off by default, bad values are sanitised', () {
    expect(AppPreferences.defaults.taskbarLyrics, isFalse);
    expect(AppPreferences.defaults.lyricsFallback, isTrue);
    final prefs = AppPreferences.fromJson({
      'taskbarLyricsColor': 'rainbow',
      'taskbarLyricsOpacity': 3,
      'taskbarLyricsOffset': 999,
    });
    expect(prefs.taskbarLyricsColor, TaskbarLyricsColor.auto);
    expect(prefs.taskbarLyricsOpacity, AppPreferences.minTaskbarLyricsOpacity);
    expect(prefs.taskbarLyricsOffset, AppPreferences.maxTaskbarLyricsOffset);
  });

  test(
    'bilingual lyrics: off by default, missing or bad values decode to off',
    () {
      // Track title and artist are sent to NetEase for translations only when
      // enabled: off by default, and a missing key (old data) or wrong type also
      // counts as off
      expect(AppPreferences.defaults.lyricsBilingual, isFalse);
      expect(AppPreferences.fromJson({}).lyricsBilingual, isFalse);
      expect(
        AppPreferences.decode(
          '{"language": "en", "lyricsFallback": true}',
        ).lyricsBilingual,
        isFalse,
      );
      expect(
        AppPreferences.fromJson({'lyricsBilingual': 'yes'}).lyricsBilingual,
        isFalse,
      );
      expect(
        AppPreferences.fromJson({'lyricsBilingual': true}).lyricsBilingual,
        isTrue,
      );
    },
  );

  test(
    'library sort and per-playlist track sorts: defaults, sanitising, updating',
    () {
      expect(AppPreferences.defaults.librarySort, LibrarySort.recent);
      expect(AppPreferences.defaults.playlistTrackSorts, isEmpty);

      expect(
        AppPreferences.fromJson({'librarySort': 'nope'}).librarySort,
        LibrarySort.recent,
      );
      expect(
        AppPreferences.fromJson({'librarySort': 'alphabetical'}).librarySort,
        LibrarySort.alphabetical,
      );
      expect(
        AppPreferences.fromJson({'playlistTrackSorts': 'x'}).playlistTrackSorts,
        isEmpty,
      );
      // Keep only entries whose key and value are both non-empty strings
      expect(
        AppPreferences.fromJson({
          'playlistTrackSorts': {
            'good': 'title',
            '': 'title',
            'badValue': 3,
            'emptyValue': '',
          },
        }).playlistTrackSorts,
        {'good': 'title'},
      );

      // withPlaylistTrackSort: add / overwrite / null deletes, other entries
      // untouched
      var prefs = AppPreferences.defaults.withPlaylistTrackSort('p1', 'title');
      expect(prefs.playlistTrackSorts, {'p1': 'title'});
      prefs = prefs
          .withPlaylistTrackSort('p1', 'artist:desc')
          .withPlaylistTrackSort('p2', 'addedAt');
      expect(prefs.playlistTrackSorts, {'p1': 'artist:desc', 'p2': 'addedAt'});
      prefs = prefs.withPlaylistTrackSort('p1', null);
      expect(prefs.playlistTrackSorts, {'p2': 'addedAt'});

      // Map equality compares contents, regardless of implementation type
      expect(
        const AppPreferences(playlistTrackSorts: {'a': 'title'}),
        AppPreferences.fromJson({
          'playlistTrackSorts': {'a': 'title'},
        }),
      );
      expect(
        const AppPreferences(playlistTrackSorts: {'a': 'title'}),
        isNot(const AppPreferences(playlistTrackSorts: {'a': 'artist'})),
      );
    },
  );

  test('proxy fields: unknown mode falls back to system, bad port to 0', () {
    final prefs = AppPreferences.fromJson({
      'proxyMode': 'socks',
      'proxyHost': '  h  ',
      'proxyPort': 70000,
    });
    expect(prefs.proxyMode, ProxyMode.system);
    expect(prefs.proxyHost, 'h');
    expect(prefs.proxyPort, 0);
  });

  test('proxy username: trimmed, wrong type falls back to empty', () {
    expect(
      AppPreferences.fromJson({'proxyUsername': '  bob  '}).proxyUsername,
      'bob',
    );
    expect(AppPreferences.fromJson({'proxyUsername': 42}).proxyUsername, '');
    expect(AppPreferences.defaults.proxyUsername, '');
  });

  test('empty or corrupt data falls back to defaults', () {
    expect(AppPreferences.decode(''), AppPreferences.defaults);
    expect(AppPreferences.decode('{not json'), AppPreferences.defaults);
    expect(AppPreferences.decode('[1, 2]'), AppPreferences.defaults);
  });

  test('unknown enums, wrong types and out-of-range values are sanitised', () {
    final prefs = AppPreferences.fromJson({
      'language': 'klingon',
      'lyricsScale': 9.0,
      'lyricsAlign': 42,
      'defaultRepeatMode': 'forever',
      'startPage': null,
      'rememberWindow': 'yes',
      'connectEnabled': false,
      'remoteLyricsLeadMs': 99999,
    });
    expect(prefs.language, AppPreferences.defaults.language);
    expect(prefs.lyricsScale, AppPreferences.maxLyricsScale);
    expect(prefs.lyricsAlign, LyricsAlign.left);
    expect(prefs.defaultRepeatMode, SpotifyRepeatMode.off);
    expect(prefs.startPage, StartPage.home);
    expect(prefs.rememberWindow, isTrue);
    expect(prefs.connectEnabled, isFalse);
    expect(prefs.remoteLyricsLeadMs, AppPreferences.maxRemoteLyricsLeadMs);
  });

  test('copyWith changes only the given field', () {
    final prefs = AppPreferences.defaults.copyWith(lyricsScale: 0.9);
    expect(prefs.lyricsScale, 0.9);
    expect(prefs.copyWith(lyricsScale: 1.0), AppPreferences.defaults);
  });

  test(
    'AMLL appended after QQ by older settings moves back once, then stays put',
    () {
      const migrated = [
        LyricsSource.spotify,
        LyricsSource.amllTtml,
        LyricsSource.qqMusic,
        LyricsSource.netease,
        LyricsSource.lrclib,
      ];
      // Saved before AMLL existed, or re-saved with AMLL appended at the end.
      for (final saved in [
        ['spotify', 'qqMusic', 'netease', 'lrclib'],
        ['spotify', 'qqMusic', 'netease', 'lrclib', 'amllTtml'],
      ]) {
        final prefs = AppPreferences.fromJson({'lyricsSourceOrder': saved});
        expect(prefs.lyricsSourceOrder, migrated);
      }
      // A user's own order around AMLL is otherwise kept.
      expect(
        AppPreferences.fromJson({
          'lyricsSourceOrder': ['netease', 'spotify', 'lrclib', 'qqMusic'],
        }).lyricsSourceOrder,
        [
          LyricsSource.netease,
          LyricsSource.spotify,
          LyricsSource.amllTtml,
          LyricsSource.lrclib,
          LyricsSource.qqMusic,
        ],
      );

      // After migration the saved order is authoritative, even with AMLL last.
      final chosen = AppPreferences.defaults.copyWith(
        lyricsSourceOrder: const [
          LyricsSource.spotify,
          LyricsSource.qqMusic,
          LyricsSource.netease,
          LyricsSource.lrclib,
          LyricsSource.amllTtml,
        ],
      );
      expect(
        AppPreferences.fromJson(chosen.toJson()).lyricsSourceOrder,
        chosen.lyricsSourceOrder,
      );
    },
  );

  test('rich lyrics preferences defaults, round-trip, and sanitisation', () {
    expect(AppPreferences.defaults.richLyricsEnabled, isFalse);
    expect(AppPreferences.defaults.lyricsKaraoke, isTrue);
    expect(AppPreferences.defaults.lyricsParticles, LyricsParticles.defaults);
    // Small text, always in view: only on request.
    expect(AppPreferences.defaults.taskbarLyricsParticles.visible, isFalse);
    expect(AppPreferences.fromJson({}).taskbarLyricsParticles.visible, isFalse);
    expect(AppPreferences.defaults.lyricsPreferRich, isTrue);
    expect(AppPreferences.defaults.lyricsAutoPronunciation, isFalse);
    expect(AppPreferences.defaults.amllMirrorUrl, '');
    expect(AppPreferences.defaults.lyricsSourceOrder, [
      LyricsSource.spotify,
      LyricsSource.amllTtml,
      LyricsSource.qqMusic,
      LyricsSource.netease,
      LyricsSource.lrclib,
    ]);

    // Existing saved JSON from older versions (without richLyricsEnabled) stays OFF by default.
    final legacy = AppPreferences.fromJson({
      'lyricsKaraoke': true,
      'lyricsPreferRich': true,
    });
    expect(legacy.richLyricsEnabled, isFalse);
    expect(legacy.lyricsKaraoke, isTrue);
    expect(legacy.lyricsPreferRich, isTrue);
    expect(legacy.lyricsAutoPronunciation, isFalse);
    expect(legacy.amllMirrorUrl, '');

    final bad = AppPreferences.fromJson({
      'richLyricsEnabled': 'yes',
      'lyricsKaraoke': 'no',
      'lyricsParticles': 'thousands',
      'lyricsPreferRich': 0,
      'lyricsAutoPronunciation': 'yes',
      'amllMirrorUrl': 42,
    });
    expect(bad.richLyricsEnabled, isFalse);
    expect(bad.lyricsKaraoke, isTrue);
    expect(bad.lyricsParticles, LyricsParticles.defaults);
    expect(bad.lyricsPreferRich, isTrue);
    expect(bad.lyricsAutoPronunciation, isFalse);
    expect(bad.amllMirrorUrl, '');

    final enabled = AppPreferences.defaults.copyWith(richLyricsEnabled: true);
    expect(enabled.richLyricsEnabled, isTrue);
    expect(enabled == AppPreferences.defaults, isFalse);
    expect(AppPreferences.decode(enabled.encode()), enabled);

    final trimmed = AppPreferences.fromJson({
      'amllMirrorUrl': '  https://mirror.example.com/amll  ',
    });
    expect(trimmed.amllMirrorUrl, 'https://mirror.example.com/amll');
    expect(
      AppPreferences.defaults
          .copyWith(amllMirrorUrl: '  https://a.test  ')
          .amllMirrorUrl,
      'https://a.test',
    );
  });

  test(
    'lyricsCacheTtlDays defaults, round-trip, never(0), and sanitisation',
    () {
      expect(
        AppPreferences.defaults.lyricsCacheTtlDays,
        AppPreferences.defaultLyricsCacheTtlDays,
      );
      expect(AppPreferences.defaultLyricsCacheTtlDays, 30);
      expect(AppPreferences.fromJson({}).lyricsCacheTtlDays, 30);
      expect(
        AppPreferences.fromJson({'lyricsCacheTtlDays': 0}).lyricsCacheTtlDays,
        0,
      );
      expect(
        AppPreferences.fromJson({'lyricsCacheTtlDays': 7}).lyricsCacheTtlDays,
        7,
      );
      expect(
        AppPreferences.fromJson({
          'lyricsCacheTtlDays': 9999,
        }).lyricsCacheTtlDays,
        AppPreferences.maxLyricsCacheTtlDays,
      );
      expect(
        AppPreferences.fromJson({'lyricsCacheTtlDays': -5}).lyricsCacheTtlDays,
        30,
      );
      expect(
        AppPreferences.fromJson({
          'lyricsCacheTtlDays': '30',
        }).lyricsCacheTtlDays,
        30,
      );
      expect(
        AppPreferences.defaults
            .copyWith(lyricsCacheTtlDays: 0)
            .lyricsCacheTtlDays,
        0,
      );
      expect(
        AppPreferences.defaults
            .copyWith(lyricsCacheTtlDays: -3)
            .lyricsCacheTtlDays,
        0,
      );
      expect(
        AppPreferences.defaults
            .copyWith(lyricsCacheTtlDays: 500)
            .lyricsCacheTtlDays,
        AppPreferences.maxLyricsCacheTtlDays,
      );
    },
  );

  test('the lyrics background follows the beat unless turned off', () {
    expect(AppPreferences.defaults.lyricsRhythmBackground, isTrue);
    final off = AppPreferences.defaults.copyWith(lyricsRhythmBackground: false);
    expect(AppPreferences.decode(off.encode()).lyricsRhythmBackground, isFalse);
  });
}

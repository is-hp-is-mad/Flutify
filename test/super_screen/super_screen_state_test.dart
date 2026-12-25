import 'dart:convert';

import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/shortcut_settings.dart';
import 'package:flutify_app/models/super_screen_settings.dart';
import 'package:flutify_app/services/super_screen/super_screen_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SuperScreenSettings', () {
    test('survives a round trip through the stored preferences', () {
      const settings = SuperScreenSettings(
        minimal: true,
        showPrevious: true,
        showNext: false,
        showTranslation: false,
        showCover: false,
        showTitle: false,
        showProgress: true,
        showClock: true,
        fontScale: 140,
        weight: SuperScreenWeight.regular,
        align: SuperScreenAlign.right,
        textColor: SuperScreenTextColor.accent,
        background: SuperScreenBackground.black,
        dim: 45,
        margin: 12,
        animation: SuperScreenAnimation.scale,
        particles: LyricsParticles(
          density: 100,
          kind: LyricsParticleKind.petals,
        ),
        revealWords: true,
        leadMs: -300,
        rearInset: 20,
        showGuide: false,
        displays: ['rear', 'external:HDMI'],
      );
      final json = jsonDecode(
        jsonEncode(const AppPreferences(superScreen: settings).toJson()),
      );
      expect(
        AppPreferences.fromJson(json as Map<String, dynamic>).superScreen,
        settings,
      );
    });

    test('broken or out-of-range values fall back', () {
      final settings = SuperScreenSettings.fromJson({
        'minimal': 'yes',
        'fontScale': 9999,
        'dim': -5,
        'align': 'diagonal',
        'leadMs': double.nan,
        'displays': ['rear', 3, '', 'rear'],
      });
      expect(settings.minimal, isFalse);
      expect(settings.fontScale, SuperScreenSettings.maxFontScale);
      expect(settings.dim, 0);
      expect(settings.align, SuperScreenSettings.defaults.align);
      expect(settings.leadMs, SuperScreenSettings.defaults.leadMs);
      expect(settings.displays, ['rear']);
      expect(SuperScreenSettings.fromJson(null), SuperScreenSettings.defaults);
    });

    test('minimal hides everything without forgetting the switches', () {
      const settings = SuperScreenSettings(minimal: true, showClock: true);
      expect(settings.nextVisible, isFalse);
      expect(settings.coverVisible, isFalse);
      expect(settings.clockVisible, isFalse);
      expect(settings.copyWith(minimal: false).nextVisible, isTrue);
      expect(settings.copyWith(minimal: false).clockVisible, isTrue);
    });
  });

  group('SuperScreenState', () {
    var now = 0;
    SuperScreenState state() => SuperScreenState(clockMs: () => now);
    const lines = [
      LyricLine(startTimeMs: 1000, words: 'one', translation: '一'),
      LyricLine(startTimeMs: 2000, words: 'two'),
      LyricLine(startTimeMs: 3000, words: 'three'),
    ];

    setUp(() => now = 0);

    test('extrapolates the position only while playing', () {
      final s = state()
        ..apply(
          SuperScreenState.playbackMessage(playing: true, positionMs: 500),
        );
      now = 700;
      expect(s.positionMs, 1200);
      s.apply(
        SuperScreenState.playbackMessage(playing: false, positionMs: 1200),
      );
      now = 5000;
      expect(s.positionMs, 1200);
    });

    test('finds the line at a time', () {
      final s = state()..apply(SuperScreenState.lyricsMessage(lines));
      expect(s.lineAt(999), -1);
      expect(s.lineAt(1000), 0);
      expect(s.lineAt(2999), 1);
      expect(s.lineAt(90000), 2);
    });

    test('a display that joins later gets the same state', () {
      final app = state();
      final art = Uint8List.fromList([1, 2, 3]);
      [
        SuperScreenState.styleMessage(
          settings: const SuperScreenSettings(leadMs: 200, fontScale: 120),
          shortcuts: const ShortcutSettings(),
          coverColor: 0xFF102030,
          accent: 0xFF405060,
          locale: 'zh-Hant',
          reduceMotion: true,
        ),
        SuperScreenState.trackMessage(
          const SuperScreenTrack(title: 'T', artist: 'A', durationMs: 9000),
        ),
        SuperScreenState.artMessage(art),
        SuperScreenState.lyricsMessage(lines, karaoke: true),
        SuperScreenState.playbackMessage(playing: true, positionMs: 1000),
      ].forEach(app.apply);
      now = 400;

      final mirror = state();
      const codec = StandardMessageCodec();
      for (final message in [
        SuperScreenState.displayMessage(rear: true),
        ...app.snapshot(),
      ]) {
        // The way every message takes to the other engine.
        mirror.apply(codec.decodeMessage(codec.encodeMessage(message))! as Map);
      }
      expect(mirror.rear, isTrue);
      expect(app.rear, isFalse);
      expect(mirror.track?.title, 'T');
      expect(mirror.art, art);
      expect(mirror.lines.map((l) => l.words), ['one', 'two', 'three']);
      expect(mirror.lines.first.translation, '一');
      expect(mirror.karaoke, isTrue);
      expect(mirror.positionMs, 1400);
      expect(mirror.lyricsMs, 1600);
      expect(mirror.settings, app.settings);
      expect(mirror.coverColor, 0xFF102030);
      expect(mirror.locale, 'zh-Hant');
      expect(mirror.reduceMotion, isTrue);
    });

    test('a broken message changes nothing', () {
      var changes = 0;
      final s = state()..addListener(() => changes++);
      s
        ..apply({'type': 'track', 'json': '{'})
        ..apply({'type': 'track', 'json': '{"title":1}'})
        ..apply({'type': 'playback'})
        ..apply({'type': 'unknown'});
      expect(changes, 0);
      expect(s.track, isNull);
    });
  });
}

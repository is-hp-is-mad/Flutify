// TEMPORARY: renders for judging the look. Never merge.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_particles.dart';
import 'package:flutify_app/models/shortcut_settings.dart';
import 'package:flutify_app/models/super_screen_settings.dart';
import 'package:flutify_app/services/super_screen/super_screen_state.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/lyrics/karaoke_line_view.dart';
import 'package:flutify_app/ui/widgets/lyrics_particle_painter.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_screen_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

LyricLine timed(String text, int start, List<int> durations) {
  final chars = text.characters.toList();
  var t = start;
  return LyricLine(
    startTimeMs: start,
    endTimeMs: start + durations.fold(0, (a, b) => a + b),
    words: text,
    wordTimings: [
      for (final (i, c) in chars.indexed)
        LyricWord(startTimeMs: t, endTimeMs: t += durations[i], text: c),
    ],
  );
}

void main() {
  final key = GlobalKey();
  const bg = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF7A3B52), Color(0xFF2B3A67), Color(0xFF14212E)],
    ),
  );
  const light = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF9BB8C9), Color(0xFFB79C8E), Color(0xFF6D8AA0)],
    ),
  );

  setUpAll(() async {
    Directory('/tmp/shots').createSync(recursive: true);
    for (final family in ['MiSans', 'Roboto']) {
      final loader = FontLoader(family);
      for (final w in ['Regular', 'Medium', 'Demibold', 'Bold']) {
        loader.addFont(
          File(
            'assets/fonts/MiSans/MiSans-$w.ttf',
          ).readAsBytes().then((b) => ByteData.sublistView(b)),
        );
      }
      await loader.load();
    }
  });

  Future<void> shot(WidgetTester tester, String name, double ratio) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: ratio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/tmp/shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  final zh = timed('昨夜的风还没有停', 0, [300, 300, 260, 700, 260, 260, 260, 1700]);
  const en = LyricLine(
    startTimeMs: 0,
    endTimeMs: 3600,
    words: 'Hold on to me tonight',
    wordTimings: [
      LyricWord(startTimeMs: 0, endTimeMs: 700, text: 'Hold '),
      LyricWord(startTimeMs: 700, endTimeMs: 1100, text: 'on '),
      LyricWord(startTimeMs: 1100, endTimeMs: 1300, text: 'to '),
      LyricWord(startTimeMs: 1300, endTimeMs: 1700, text: 'me '),
      LyricWord(startTimeMs: 1700, endTimeMs: 3600, text: 'tonight'),
    ],
  );

  for (final (name, line, deco) in [('zh', zh, bg), ('en', en, light)]) {
    testWidgets('lyrics $name', (tester) async {
      tester.view
        ..physicalSize = const Size(1179, 900)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final position = ValueNotifier(Duration.zero);
      Widget host(LyricsParticles amount) => MaterialApp(
        theme: ThemeData.dark().copyWith(extensions: [FlutifyTokens.fallback]),
        home: RepaintBoundary(
          key: key,
          child: DecoratedBox(
            decoration: deco,
            child: DefaultTextStyle(
              style: const TextStyle(fontFamily: 'MiSans'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 30, 24, 0),
                child: Column(
                  children: [
                    for (final (i, l) in [line, line, line].indexed)
                      KaraokeLineView(
                        line: l,
                        position: position,
                        isPlaying: false,
                        isActive: i == 1,
                        particles: amount,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      for (final amount in LyricsParticles.values) {
        if (amount == LyricsParticles.off) continue;
        await tester.pumpWidget(host(amount));
        await tester.pump(const Duration(seconds: 1));
        for (final ms in [900, 1800, 2900, 3700]) {
          position.value = Duration(milliseconds: ms);
          await tester.pump();
          await shot(tester, 'lyrics_${name}_${amount.index}_$ms', 2);
        }
      }
      // Consecutive frames, for flicker.
      if (name == 'zh') {
        await tester.pumpWidget(host(LyricsParticles.medium));
        for (var i = 0; i < 40; i++) {
          position.value = Duration(milliseconds: 1500 + i * 33);
          await tester.pump();
          await shot(tester, 'seq_${i.toString().padLeft(2, '0')}', 1);
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (name, line, size, color) in [
    ('zh', zh, const Size(1280, 720), SuperScreenTextColor.white),
    ('en', en, const Size(1280, 720), SuperScreenTextColor.cover),
    (
      'rear',
      zh,
      const Size(976 / 2.8125, 596 / 2.8125),
      SuperScreenTextColor.white,
    ),
  ]) {
    testWidgets('super $name', (tester) async {
      tester.view
        ..physicalSize = size * 2
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      for (final amount in [LyricsParticles.medium, LyricsParticles.many]) {
        final state = SuperScreenState(clockMs: () => 0);
        [
          SuperScreenState.displayMessage(rear: name == 'rear'),
          SuperScreenState.styleMessage(
            settings: SuperScreenSettings(
              animation: SuperScreenAnimation.none,
              textColor: color,
              particles: amount,
              background: name == 'rear'
                  ? SuperScreenBackground.black
                  : SuperScreenBackground.flow,
            ),
            shortcuts: const ShortcutSettings(),
            coverColor: 0xFF9A4A66,
            accent: 0xFF1ED760,
            locale: 'zh',
            reduceMotion: false,
          ),
          SuperScreenState.trackMessage(
            const SuperScreenTrack(
              title: 'Song',
              artist: 'Singer',
              durationMs: 9000,
            ),
          ),
          SuperScreenState.lyricsMessage([
            line,
            const LyricLine(startTimeMs: 6000, words: '下一句歌词在这里'),
          ], karaoke: true),
        ].forEach(state.apply);
        await tester.pumpWidget(
          MaterialApp(
            home: RepaintBoundary(
              key: key,
              child: SuperScreenView(
                state: state,
                backdrop: const DecoratedBox(decoration: bg),
                idleText: '',
              ),
            ),
          ),
        );
        for (final ms in [900, 1800, 2900, 3700]) {
          state.apply(
            SuperScreenState.playbackMessage(playing: false, positionMs: ms),
          );
          await tester.pump();
          await shot(
            tester,
            'super_${name}_${amount.index}_$ms',
            name == 'rear' ? 2.8125 : 1,
          );
        }
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      }
    });
  }

  test('cost', () {
    final words = [
      for (var i = 0; i < 40; i++)
        ParticleWord(
          startMs: i * 250,
          endMs: (i + 1) * 250,
          boxes: [
            ui.TextBox.fromLTRBD(
              i * 20.0,
              0,
              i * 20.0 + 20,
              40,
              TextDirection.ltr,
            ),
          ],
        ),
    ];
    for (final amount in LyricsParticles.values) {
      final watch = Stopwatch()..start();
      var specks = 0;
      for (var f = 0; f < 6000; f++) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        LyricsParticlePainter.paint(
          canvas,
          words: words,
          ms: f % 9000 + 500,
          amount: amount,
          fontSize: 30,
          color: Colors.white,
        );
        recorder.endRecording().dispose();
      }
      final us = watch.elapsedMicroseconds / 6000;
      LyricsParticlePainter.visit(
        words: words,
        ms: 5000,
        amount: amount,
        fontSize: 30,
        draw: (_, _, _, _) => specks++,
      );
      // ignore: avoid_print
      print(
        'COST ${amount.name}: ${us.toStringAsFixed(1)} us/frame, $specks specks',
      );
    }
  });
}

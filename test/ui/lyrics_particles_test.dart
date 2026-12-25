import 'dart:ui' as ui;

import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_particles.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/lyrics/karaoke_line_view.dart';
import 'package:flutify_app/ui/widgets/lyrics_particle_painter.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_line_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Speck = ({double x, double y, double radius, double alpha});

/// Light specks of word-by-word lyrics: where and when they appear, and that
/// they cost nothing while nobody sings.
void main() {
  ui.TextBox box(
    double left,
    double right, {
    double top = 0,
    bool rtl = false,
  }) => ui.TextBox.fromLTRBD(
    left,
    top,
    right,
    top + 40,
    rtl ? TextDirection.rtl : TextDirection.ltr,
  );

  List<_Speck> at(
    List<ParticleWord> words,
    int ms, {
    LyricsParticles amount = LyricsParticles.medium,
  }) {
    final specks = <_Speck>[];
    LyricsParticlePainter.visit(
      words: words,
      ms: ms,
      amount: amount,
      fontSize: 30,
      draw: (x, y, radius, alpha) =>
          specks.add((x: x, y: y, radius: radius, alpha: alpha)),
    );
    return specks;
  }

  group('LyricsParticlePainter', () {
    final words = [
      ParticleWord(startMs: 1000, endMs: 3000, boxes: [box(0, 100)]),
      ParticleWord(startMs: 3000, endMs: 4000, boxes: [box(100, 200)]),
    ];

    test('only while a word is sung and shortly after', () {
      expect(at(words, 0), isEmpty);
      expect(at(words, 1000), isEmpty);
      expect(at(words, 2500), isNotEmpty);
      expect(at(words, 4000), isNotEmpty);
      expect(at(words, 4000 + LyricsParticlePainter.maxLifeMs), isEmpty);
      expect(at(words, 2500, amount: LyricsParticles.off), isEmpty);
    });

    test('the setting changes how many there are, within bounds', () {
      int most(LyricsParticles amount) => [
        for (var ms = 1000; ms < 5500; ms += 50)
          at(words, ms, amount: amount).length,
      ].reduce((a, b) => a > b ? a : b);
      final few = most(LyricsParticles.few);
      final medium = most(LyricsParticles.medium);
      final many = most(LyricsParticles.many);
      expect(few, lessThan(medium));
      expect(medium, lessThan(many));
      expect(many, lessThan(100));
    });

    test('very short words get no more than their share', () {
      final rap = [
        for (var i = 0; i < 100; i++)
          ParticleWord(
            startMs: i * 60,
            endMs: (i + 1) * 60,
            boxes: [box(i * 10, i * 10 + 10)],
          ),
      ];
      expect(at(rap, 5000).length, inInclusiveRange(15, 50));
    });

    test('depend on the position alone, so they freeze and seek with it', () {
      expect(at(words, 2500), at(words, 2500));
    });

    test('appear, move and fade without a jump', () {
      // One word short enough for a handful of specks, told apart by order.
      final one = [
        ParticleWord(startMs: 0, endMs: 400, boxes: [box(0, 100)]),
      ];
      var before = <_Speck>[];
      var peak = 0.0;
      for (var ms = 0; ms <= 400 + LyricsParticlePainter.maxLifeMs; ms += 4) {
        final now = at(one, ms, amount: LyricsParticles.few);
        if (now.length == before.length) {
          for (var i = 0; i < now.length; i++) {
            expect((now[i].alpha - before[i].alpha).abs(), lessThan(.06));
            expect((now[i].x - before[i].x).abs(), lessThan(.5));
            expect((now[i].y - before[i].y).abs(), lessThan(.5));
            if (now[i].alpha > peak) peak = now[i].alpha;
          }
        } else {
          // Whichever came or went was all but invisible.
          final longer = now.length > before.length ? now : before;
          expect(
            longer.map((s) => s.alpha).reduce((a, b) => a < b ? a : b),
            lessThan(.06),
          );
        }
        before = now;
      }
      expect(peak, greaterThan(.4));
    });

    test('start at the edge of the sweep and rise', () {
      final specks = at(words, 3000);
      expect(specks.map((s) => s.x), everyElement(inInclusiveRange(-10, 125)));
      expect(specks.map((s) => s.y), everyElement(inInclusiveRange(-50, 30)));

      final rtl = [
        ParticleWord(startMs: 0, endMs: 2000, boxes: [box(0, 400, rtl: true)]),
      ];
      expect(at(rtl, 300).map((s) => s.x), everyElement(greaterThan(300)));
      final wrapped = [
        ParticleWord(
          startMs: 0,
          endMs: 8000,
          boxes: [box(300, 400), box(0, 100, top: 200)],
        ),
      ];
      expect(at(wrapped, 2000).map((s) => s.y), everyElement(lessThan(100)));
      expect(at(wrapped, 7900).map((s) => s.y), everyElement(greaterThan(100)));
    });
  });

  group('lyrics screen', () {
    const line = LyricLine(
      startTimeMs: 0,
      endTimeMs: 2000,
      words: 'Hello',
      wordTimings: [LyricWord(startTimeMs: 0, endTimeMs: 2000, text: 'Hello')],
    );
    final boundary = GlobalKey();

    Widget host(
      ValueNotifier<Duration> position, {
      LyricsParticles particles = LyricsParticles.many,
      bool active = true,
      bool playing = false,
      bool reduceMotion = false,
      bool powerSaving = false,
    }) => MaterialApp(
      theme: ThemeData.dark().copyWith(
        extensions: [FlutifyTokens.fallback.copyWith(powerSaving: powerSaving)],
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: Center(
        child: RepaintBoundary(
          key: boundary,
          child: Padding(
            padding: const EdgeInsets.all(60),
            child: KaraokeLineView(
              line: line,
              position: position,
              isPlaying: playing,
              isActive: active,
              particles: particles,
            ),
          ),
        ),
      ),
    );

    /// Whether anything is drawn above the text, where only specks get.
    Future<bool> specksShown(WidgetTester tester) async {
      final image = (await tester.runAsync(
        () =>
            (boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(),
      ))!;
      final data = (await tester.runAsync(image.toByteData))!;
      final width = image.width;
      image.dispose();
      for (var i = 0; i < width * 58 * 4; i += 4) {
        if (data.getUint8(i + 3) > 4) return true;
      }
      return false;
    }

    testWidgets('rise from the line being sung, and only from it', (
      tester,
    ) async {
      final position = ValueNotifier(const Duration(milliseconds: 1900));
      addTearDown(position.dispose);
      await tester.pumpWidget(host(position));
      await tester.pump(const Duration(seconds: 1));
      expect(await specksShown(tester), isTrue);
      // Paused: they hang still and nothing asks for another frame.
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(host(position, particles: LyricsParticles.off));
      await tester.pump();
      expect(await specksShown(tester), isFalse);

      await tester.pumpWidget(host(position));
      await tester.pumpWidget(host(position, active: false));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(await specksShown(tester), isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stay away with reduced motion and power saving', (
      tester,
    ) async {
      final position = ValueNotifier(const Duration(milliseconds: 1900));
      addTearDown(position.dispose);
      await tester.pumpWidget(host(position, reduceMotion: true));
      await tester.pump(const Duration(seconds: 1));
      expect(await specksShown(tester), isFalse);
      await tester.pumpWidget(host(position, powerSaving: true));
      await tester.pump(const Duration(seconds: 1));
      expect(await specksShown(tester), isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('leave no ticker running after the line', (tester) async {
      final position = ValueNotifier(const Duration(milliseconds: 1900));
      addTearDown(position.dispose);
      await tester.pumpWidget(host(position, playing: true));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(await specksShown(tester), isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('super screen draws them in the text color', (tester) async {
    final position = ValueNotifier(900);
    addTearDown(position.dispose);
    Future<void> pump(LyricsParticles particles) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SuperLineText(
            'word',
            style: const TextStyle(color: Color(0xFFFF8040)),
            maxFontSize: 60,
            words: const [SuperWord(start: 0, end: 4, startMs: 0, endMs: 1000)],
            positionMs: position,
            particles: particles,
          ),
        ),
      ),
    );
    int drawn() {
      var count = 0;
      tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(SuperLineText),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!
          .paint(_CountingCanvas(() => count++), const Size(240, 60));
      return count;
    }

    await pump(LyricsParticles.off);
    expect(drawn(), 0);
    await pump(LyricsParticles.many);
    expect(drawn(), greaterThan(5));
    position.value = 5000;
    expect(drawn(), 0);
  });
}

/// Counts drawn rectangles, which is what the specks are; ignores the rest.
class _CountingCanvas implements Canvas {
  final VoidCallback onRect;

  _CountingCanvas(this.onRect);

  @override
  void drawRect(Rect rect, Paint paint) => onRect();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

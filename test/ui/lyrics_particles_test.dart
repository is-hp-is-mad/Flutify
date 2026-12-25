import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_particles.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/lyrics/karaoke_line_view.dart';
import 'package:flutify_app/ui/screens/settings/widgets/lyrics_particles_tile.dart';
import 'package:flutify_app/ui/widgets/lyrics_particles/glyph_points.dart';
import 'package:flutify_app/ui/widgets/lyrics_particles/particle_painter.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_line_text.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Words built out of particles: where the particles are, how many, and that
/// they cost nothing while nobody sings.
void main() {
  const style = TextStyle(fontSize: 40, color: Colors.white);
  const full = LyricsParticles(density: LyricsParticles.maxDensity);

  setUp(GlyphPoints.debugReset);

  /// Lets the glyphs be sampled, which happens outside the test's fake time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
    }
    await tester.pump();
  }

  test('settings from before the slider are carried over', () {
    expect(LyricsParticles.fromJson('off').visible, isFalse);
    final densities = [
      for (final old in ['few', 'medium', 'many'])
        LyricsParticles.fromJson(old).density,
    ];
    expect(densities, [30, LyricsParticles.defaults.density, 100]);
    expect(LyricsParticles.fromJson(null), LyricsParticles.defaults);
    expect(
      LyricsParticles.fromJson({'density': 900, 'kind': 'confetti'}),
      const LyricsParticles(density: 100),
    );
    const snow = LyricsParticles(density: 7, kind: LyricsParticleKind.snow);
    expect(LyricsParticles.fromJson(snow.toJson()), snow);
  });

  test('points cover the ink evenly, however few are used', () {
    const width = 80, height = 60;
    final alpha = Uint8List(width * height);
    bool ink(int x, int y) => x >= 10 && x < 70 && y >= 20 && y < 40;
    for (var i = 0; i < alpha.length; i++) {
      if (ink(i % width, i ~/ width)) alpha[i] = 255;
    }
    final picked = GlyphPoints.spread(alpha, width, height);
    expect(picked.toSet(), hasLength(picked.length));
    expect(picked.length, greaterThan(150));
    expect(
      picked.every((i) => ink(i % width, i ~/ width)),
      isTrue,
      reason: 'all of them on the ink',
    );
    // A fifth of them still leaves no hole in either half.
    final few = picked.take(picked.length ~/ 5).toList();
    final left = few.where((i) => i % width < 40).length;
    expect(left / few.length, inInclusiveRange(.35, .65));
  });

  group('LyricsParticlePainter', () {
    ParticleWord word(String text, int start, int end, double left) =>
        ParticleWord(
          text: text,
          startMs: start,
          endMs: end,
          left: left,
          baseline: 40,
          width: 40.0 * text.length,
        );
    final words = [word('ab', 1000, 2000, 0), word('cd', 2000, 3000, 80)];

    Future<void> load(WidgetTester tester, List<ParticleWord> words) async {
      for (var i = 0; i < 100; i++) {
        if (LyricsParticlePainter.ready(words, style)) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
        await tester.pump();
      }
      fail('never ready');
    }

    List<Offset> at(
      List<ParticleWord> words,
      int ms, {
      LyricsParticles particles = full,
    }) {
      final canvas = _AtlasCanvas();
      LyricsParticlePainter.paint(
        canvas,
        words: words,
        ms: ms,
        particles: particles,
        fontSize: 40,
        deviceScale: 3,
        color: Colors.white,
      );
      return canvas.particles;
    }

    testWidgets('fill a word as it is sung, and stay in it', (tester) async {
      await load(tester, words);
      expect(at(words, 0), isEmpty);
      expect(at(words, 1500, particles: LyricsParticles.off), isEmpty);
      final half = at(words, 1500);
      final first = at(words, 2000);
      final all = at(words, 3800);
      expect(half, isNotEmpty);
      expect(first.length, greaterThan(half.length));
      expect(all.length, greaterThan(first.length * 1.5));
      // At rest: inside the words, give or take a gentle sway. The test font
      // draws squares from the baseline up.
      for (final p in all) {
        expect(p.dx, inInclusiveRange(-2, 162));
        expect(p.dy, inInclusiveRange(-2, 52));
      }
      // Long after the line they no longer move, so no frame is needed.
      expect(at(words, 9000), at(words, 20000));
      expect(at(words, 1700), at(words, 1700), reason: 'follow a seek');
    });

    testWidgets('density and kind decide how many there are', (tester) async {
      await load(tester, words);
      final counts = [
        for (final density in [5, 30, 60, 100])
          at(words, 5000, particles: LyricsParticles(density: density)).length,
      ];
      expect(counts, [...counts]..sort());
      expect(counts.first, greaterThan(0));
      expect(counts.last, greaterThan(counts[1] * 2.5));
      for (final kind in LyricsParticleKind.values) {
        expect(
          at(words, 5000, particles: full.copyWith(kind: kind)).length,
          counts.last,
        );
      }
    });

    testWidgets('a long line stays within bounds', (tester) async {
      final long = [
        for (var i = 0; i < 60; i++) word('ab', i * 100, i * 100 + 100, i * 80),
      ];
      await load(tester, long);
      final count = at(long, 60000).length;
      expect(count, lessThanOrEqualTo(LyricsParticlePainter.maxPerLine));
      expect(count, greaterThan(LyricsParticlePainter.maxPerLine * .8));
    });

    testWidgets('move without a jump', (tester) async {
      final one = [word('a', 0, 400, 0)];
      await load(tester, one);
      var before = <Offset>[];
      for (var ms = 0; ms <= 2500; ms += 8) {
        final now = at(one, ms, particles: const LyricsParticles(density: 10));
        if (now.length == before.length) {
          for (var i = 0; i < now.length; i++) {
            expect((now[i] - before[i]).distance, lessThan(1.5));
          }
        }
        before = now;
      }
      expect(before, isNotEmpty);
    });
  });

  group('lyrics screen', () {
    const line = LyricLine(
      startTimeMs: 0,
      endTimeMs: 900,
      words: 'Hello',
      wordTimings: [LyricWord(startTimeMs: 0, endTimeMs: 900, text: 'Hello')],
    );

    Widget host(
      ValueNotifier<Duration> position, {
      LyricsParticles particles = full,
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
        child: KaraokeLineView(
          line: line,
          position: position,
          isPlaying: playing,
          isActive: active,
          particles: particles,
        ),
      ),
    );

    bool shown() {
      final canvas = _AtlasContext();
      _find(
        find.byType(KaraokeLineView).evaluate().single.renderObject!,
        '_RenderKaraokeWrap',
      ).paint(canvas, Offset.zero);
      return canvas.canvas.particles.isNotEmpty;
    }

    testWidgets('build the line being sung, and only that one', (tester) async {
      final position = ValueNotifier(const Duration(milliseconds: 800));
      addTearDown(position.dispose);
      await tester.pumpWidget(host(position));
      expect(shown(), isFalse, reason: 'plain text until they are known');
      await settle(tester);
      expect(shown(), isTrue);

      await tester.pumpWidget(host(position, particles: LyricsParticles.off));
      await tester.pump();
      expect(shown(), isFalse);

      await tester.pumpWidget(host(position));
      await tester.pumpWidget(host(position, active: false));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(shown(), isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('stay away with reduced motion and power saving', (
      tester,
    ) async {
      final position = ValueNotifier(const Duration(milliseconds: 800));
      addTearDown(position.dispose);
      await tester.pumpWidget(host(position, reduceMotion: true));
      await settle(tester);
      expect(shown(), isFalse);
      await tester.pumpWidget(host(position, powerSaving: true));
      // The theme fades over.
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(shown(), isFalse);
    });

    testWidgets('stay in the line without keeping a ticker running', (
      tester,
    ) async {
      final position = ValueNotifier(const Duration(milliseconds: 800));
      addTearDown(position.dispose);
      await tester.pumpWidget(host(position, playing: true));
      await settle(tester);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(shown(), isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('super screen', () {
    const words = [
      SuperWord(start: 0, end: 4, startMs: 0, endMs: 1000),
      SuperWord(start: 5, end: 9, startMs: 1000, endMs: 2000),
    ];

    Future<_AtlasCanvas> draw(
      WidgetTester tester,
      int ms, {
      LyricsParticles particles = full,
      bool reveal = false,
    }) async {
      final position = ValueNotifier(ms);
      addTearDown(position.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SuperLineText(
              'word next',
              style: const TextStyle(color: Color(0xFFFF8040)),
              maxFontSize: 60,
              words: words,
              positionMs: position,
              particles: particles,
              reveal: reveal,
            ),
          ),
        ),
      );
      await settle(tester);
      final canvas = _AtlasCanvas();
      tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(SuperLineText),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!
          .paint(canvas, const Size(540, 75));
      return canvas;
    }

    testWidgets('draws them in the text color', (tester) async {
      expect(
        (await draw(tester, 900, particles: LyricsParticles.off)).particles,
        isEmpty,
      );
      final canvas = await draw(tester, 900);
      expect(canvas.particles.length, greaterThan(50));
      expect(canvas.colors.map((c) => c & 0xFFFFFF).toSet(), {0xFF8040});
    });

    testWidgets('reveal draws nothing before a word is sung', (tester) async {
      const off = LyricsParticles.off;
      expect((await draw(tester, 0, particles: off)).paragraphs, 1);
      expect(
        (await draw(tester, 0, particles: off, reveal: true)).paragraphs,
        0,
      );
      final canvas = await draw(tester, 500, particles: off, reveal: true);
      expect(canvas.paragraphs, 1);
      // Nothing of the second word yet, whose turn comes at 1000.
      expect(canvas.clip!.right, lessThanOrEqualTo(4 * 60));
    });
  });

  testWidgets('the slider shows its value at the thumb and at the pointer', (
    tester,
  ) async {
    var value = const LyricsParticles(density: 50);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: StatefulBuilder(
                builder: (context, setState) => LyricsParticlesTile(
                  selected: value,
                  onChanged: (v) => setState(() => value = v),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final bubble = find.byType(LyricsParticlesPreview);
    int shown() =>
        tester.widget<LyricsParticlesPreview>(bubble).particles.density;
    final slider = tester.getRect(find.byType(Slider));
    expect(bubble, findsNothing);

    // A finger: the bubble stays above it and follows.
    final finger = await tester.startGesture(slider.center);
    await finger.moveBy(const Offset(30, 0));
    await tester.pump();
    final before = shown();
    final from = tester.getRect(bubble);
    expect(from.bottom, lessThan(slider.top));
    expect(before, greaterThan(50));
    await finger.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(shown(), greaterThan(before));
    expect(tester.getRect(bubble).left - from.left, closeTo(40, 3));
    expect(value.density, 50, reason: 'chosen on release');
    final chosen = shown();
    await finger.up();
    await tester.pump();
    expect(value.density, chosen);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(bubble, findsNothing);

    // A mouse: the value under it, without choosing anything.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(slider.centerLeft + const Offset(60, 0));
    await tester.pump();
    expect(shown(), lessThan(25));
    expect(value.density, chosen);
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await tester.pump();
    expect(bubble, findsNothing);

    // Another kind shows itself for a moment.
    await tester.tap(find.text('雪花'));
    await tester.pump();
    await tester.pump();
    expect(value.kind, LyricsParticleKind.snow);
    expect(bubble, findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(bubble, findsNothing);
  });
}

RenderObject _find(RenderObject root, String type) {
  RenderObject? found;
  void visit(RenderObject object) {
    if (object.runtimeType.toString() == type) found ??= object;
    object.visitChildren(visit);
  }

  visit(root);
  return found!;
}

class _AtlasContext extends Fake implements PaintingContext {
  @override
  final _AtlasCanvas canvas = _AtlasCanvas();
}

/// Remembers the middle of every particle drawn, and ignores the rest.
class _AtlasCanvas implements Canvas {
  final List<Offset> particles = [];
  final List<int> colors = [];
  int paragraphs = 0;
  Rect? clip;

  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List transforms,
    Float32List rects,
    Int32List? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) {
    for (var i = 0; i < transforms.length; i += 4) {
      final half = (rects[i + 2] - rects[i]) / 2;
      final cos = transforms[i], sin = transforms[i + 1];
      particles.add(
        Offset(
          transforms[i + 2] + (cos - sin) * half,
          transforms[i + 3] + (sin + cos) * half,
        ),
      );
    }
    this.colors.addAll(colors!);
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) => paragraphs++;

  @override
  void clipPath(Path path, {bool doAntiAlias = true}) =>
      clip = path.getBounds();

  @override
  Rect getLocalClipBounds() => Rect.largest;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

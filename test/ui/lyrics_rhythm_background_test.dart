import 'dart:async';
import 'dart:math' as math;

import 'package:flutify_app/services/audio/audio_rhythm.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/widgets/apple_music_background.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_background.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('desktop background (LiquidArtworkBackground)', () {
    const channel = MethodChannel('com.flutify/audio_rhythm');
    final calls = <String>[];

    setUp(() {
      calls.clear();
      AudioRhythm.debugReset();
      AudioRhythm.debugSupportedOverride = true;
      AudioRhythm.stopDelay = Duration.zero;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return switch (call.method) {
              'start' => true,
              'sample' => <Object?>[0.9, 0.6, 1.0],
              _ => null,
            };
          });
    });

    tearDown(() {
      AudioRhythm.debugSupportedOverride = null;
      AudioRhythm.debugReset();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Widget host({required bool rhythm, bool animate = true}) => MaterialApp(
      home: SizedBox.expand(
        child: LiquidArtworkBackground(
          imageUrl: '',
          animate: animate,
          rhythm: rhythm,
        ),
      ),
    );

    double lightOf(WidgetTester tester) {
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(LiquidArtworkBackground),
          matching: find.byType(CustomPaint),
        ),
      );
      final painter = paint.painter! as LiquidArtworkPainter;
      return painter.rhythm!.value.lights.reduce(math.max);
    }

    testWidgets('follows the beat while playing', (tester) async {
      await tester.pumpWidget(host(rhythm: true));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(calls.first, 'start');
      expect(calls.where((c) => c == 'sample').length, greaterThan(5));
      expect(lightOf(tester), greaterThan(0.2));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(calls.last, 'stop');
    });

    testWidgets('stops capture while the app is in the background', (
      tester,
    ) async {
      await tester.pumpWidget(host(rhythm: true));
      await tester.pump(const Duration(milliseconds: 34));
      expect(calls.last, isNot('stop'));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 34));
      expect(calls.last, 'stop');

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 34));
      expect(calls.where((c) => c == 'start').length, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('captures nothing when the setting is off', (tester) async {
      await tester.pumpWidget(host(rhythm: false));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(calls, isEmpty);
      expect(lightOf(tester), 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('pausing returns to the plain flow and stops capture', (
      tester,
    ) async {
      await tester.pumpWidget(host(rhythm: true));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(lightOf(tester), greaterThan(0));

      final playing = lightOf(tester);

      await tester.pumpWidget(host(rhythm: false));
      await tester.pump(const Duration(milliseconds: 34));
      expect(calls.last, 'stop');
      // Eases back instead of snapping to the plain flow in one frame.
      expect(lightOf(tester), greaterThan(0));
      expect(lightOf(tester), lessThan(playing));
      final samples = calls.where((c) => c == 'sample').length;
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(lightOf(tester), 0);
      expect(calls.where((c) => c == 'sample').length, samples);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('leaving the lyrics right after a beat', () {
    // As in the group above: a capture that reports a beat at every reading.
    const channel = MethodChannel('com.flutify/audio_rhythm');

    setUp(() {
      AudioRhythm.debugReset();
      AudioRhythm.debugSupportedOverride = true;
      AudioRhythm.stopDelay = Duration.zero;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            return switch (call.method) {
              'start' => true,
              'sample' => <Object?>[0.9, 0.6, 1.0],
              _ => null,
            };
          });
    });

    tearDown(() {
      AudioRhythm.debugSupportedOverride = null;
      AudioRhythm.debugReset();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Widget host({required bool lyrics, bool tickers = true}) => MaterialApp(
      home: TickerMode(
        enabled: tickers,
        child: LiquidArtworkBackground(
          imageUrl: '',
          animate: lyrics,
          rhythm: lyrics,
        ),
      ),
    );

    LiquidArtworkPainter painterOf(WidgetTester tester) {
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(LiquidArtworkBackground),
          matching: find.byType(CustomPaint),
        ),
      );
      return paint.painter! as LiquidArtworkPainter;
    }

    double brightest(WidgetTester tester) =>
        painterOf(tester).rhythm!.value.lights.reduce(math.max);

    Future<void> playSome(WidgetTester tester) async {
      await tester.pumpWidget(host(lyrics: true));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(brightest(tester), greaterThan(0.2));
    }

    testWidgets('the light fades out instead of freezing', (tester) async {
      await playSome(tester);
      final lit = brightest(tester);

      await tester.pumpWidget(host(lyrics: false));
      final phase = painterOf(tester).phase.value;
      // A place that is just opening may go on for a moment.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(brightest(tester), inExclusiveRange(0, lit));
      expect(LiquidArtworkBackground.debugRunningTimers, 1);
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(painterOf(tester).rhythm!.value, same(RhythmLook.still));
      // The covers stood still all the while, and nothing keeps running.
      expect(painterOf(tester).phase.value, phase);
      expect(LiquidArtworkBackground.debugRunningTimers, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('hidden, it goes plain at once', (tester) async {
      await playSome(tester);
      await tester.pumpWidget(host(lyrics: true, tickers: false));
      expect(painterOf(tester).rhythm!.value, same(RhythmLook.still));
      expect(LiquidArtworkBackground.debugRunningTimers, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  group('Android background (AppleMusicBackground)', () {
    const channel = MethodChannel('com.flutify/apple_music_background');
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'create' ? 7 : null;
          });
    });

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    Widget host({required bool rhythm, bool tickers = true}) => MaterialApp(
      theme: ThemeData(extensions: [FlutifyTokens.fallback]),
      home: TickerMode(
        enabled: tickers,
        child: AppleMusicBackground(imageUrl: '', rhythm: rhythm),
      ),
    );

    testWidgets('tells motion switched off from merely being covered', (
      tester,
    ) async {
      Object? last(String key) =>
          calls.lastWhere((c) => c.method == 'configure').arguments[key];
      Widget app({bool powerSaving = false, bool reduceMotion = false}) {
        final tokens = FlutifyTokens.fallback.copyWith(
          powerSaving: powerSaving,
        );
        return MaterialApp(
          theme: ThemeData(extensions: [tokens]),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduceMotion),
            child: const AppleMusicBackground(imageUrl: '', rhythm: true),
          ),
        );
      }

      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect((last('active'), last('still')), (true, false));

      // A sheet on top: paused, but the frame may stay as it is.
      final context = tester.element(find.byType(AppleMusicBackground));
      unawaited(
        showModalBottomSheet<void>(
          context: context,
          builder: (_) => const SizedBox(height: 100),
        ),
      );
      await tester.pumpAndSettle();
      expect((last('active'), last('still')), (false, false));
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect((last('active'), last('still')), (true, false));

      await tester.pumpWidget(app(powerSaving: true));
      await tester.pumpAndSettle();
      expect((last('active'), last('still')), (false, true));

      await tester.pumpWidget(app(reduceMotion: true));
      await tester.pumpAndSettle();
      expect((last('active'), last('still')), (false, true));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('hands the native side three light colors with the cover', (
      tester,
    ) async {
      await tester.pumpWidget(host(rhythm: true));
      await tester.pumpAndSettle();
      final artwork = calls.lastWhere((c) => c.method == 'artwork').arguments;
      expect(artwork['lights'], hasLength(RhythmFollower.lightCount));
      expect(artwork['lightStrength'], inInclusiveRange(0.5, 0.9));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    Object? lastRhythm() =>
        calls.lastWhere((c) => c.method == 'configure').arguments['rhythm'];

    testWidgets('asks the native side to follow the beat only when on', (
      tester,
    ) async {
      await tester.pumpWidget(host(rhythm: true));
      await tester.pumpAndSettle();
      expect(lastRhythm(), true);

      await tester.pumpWidget(host(rhythm: false));
      await tester.pumpAndSettle();
      expect(lastRhythm(), false);

      // Hidden (covered or off screen): no analysis either.
      await tester.pumpWidget(host(rhythm: true, tickers: false));
      await tester.pumpAndSettle();
      expect(lastRhythm(), false);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}

import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutify_app/services/audio/audio_rhythm.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RhythmFollower', () {
    const frame = Duration(milliseconds: 33);
    const beat = RhythmSample(beat: 1, energy: 0.8, live: true);
    const quiet = RhythmSample(beat: 0, energy: 0.8, live: true);

    test('stays on the plain flow without live readings', () {
      final follower = RhythmFollower();
      for (var i = 0; i < 30; i++) {
        expect(follower.advance(frame, RhythmSample.silent), 1.0);
      }
      expect(follower.pulse, 0);
      expect(follower.liveMix, 0);
    });

    test('a beat swells over a few frames and then fades out', () {
      final follower = RhythmFollower();
      // Let the live mix ease in first.
      for (var i = 0; i < 60; i++) {
        follower.advance(frame, quiet);
      }
      expect(follower.liveMix, greaterThan(0.95));
      follower.advance(frame, beat);
      // No jump to full strength within one frame: that read as flicker.
      expect(follower.pulse, lessThan(0.6));
      var peak = follower.pulse;
      for (var i = 0; i < 3; i++) {
        follower.advance(frame, quiet);
        peak = math.max(peak, follower.pulse);
      }
      expect(peak, greaterThan(0.6));
      for (var i = 0; i < 10; i++) {
        follower.advance(frame, quiet);
      }
      expect(follower.pulse, lessThan(peak * 0.4));
      expect(follower.zoom, lessThan(0.06));
      expect(follower.glow, lessThan(0.2));
    });

    test('a full beat clearly swells, lights up and speeds the flow', () {
      final follower = RhythmFollower();
      for (var i = 0; i < 60; i++) {
        follower.advance(frame, quiet);
      }
      final calmZoom = follower.zoom;
      final calmGlow = follower.glow;
      var speed = 0.0;
      var zoom = 0.0;
      var glow = 0.0;
      for (var i = 0; i < 4; i++) {
        speed = math.max(speed, follower.advance(frame, i == 0 ? beat : quiet));
        zoom = math.max(zoom, follower.zoom);
        glow = math.max(glow, follower.glow);
      }
      expect(zoom - calmZoom, greaterThan(0.05));
      expect(glow - calmGlow, greaterThan(0.15));
      expect(speed, greaterThan(5));
    });

    test('louder music flows faster, silence slower', () {
      final loud = RhythmFollower();
      final soft = RhythmFollower();
      var loudSpeed = 0.0;
      var softSpeed = 0.0;
      for (var i = 0; i < 60; i++) {
        loudSpeed = loud.advance(frame, quiet);
        softSpeed = soft.advance(
          frame,
          const RhythmSample(beat: 0, energy: 0, live: true),
        );
      }
      expect(loudSpeed, greaterThan(2));
      expect(softSpeed, closeTo(0.5, 0.05));
    });

    test('eases back to the plain flow when the music stops', () {
      final follower = RhythmFollower();
      for (var i = 0; i < 60; i++) {
        follower.advance(frame, beat);
      }
      var speed = 0.0;
      for (var i = 0; i < 60; i++) {
        speed = follower.advance(frame, RhythmSample.silent);
      }
      expect(follower.liveMix, lessThan(0.05));
      expect(speed, closeTo(1, 0.1));
    });
  });

  group('AudioRhythm', () {
    const channel = MethodChannel('com.flutify/audio_rhythm');
    final calls = <String>[];
    var startResult = true;
    var sampleBeat = 0.7;

    setUp(() {
      calls.clear();
      startResult = true;
      sampleBeat = 0.7;
      AudioRhythm.debugReset();
      AudioRhythm.debugSupportedOverride = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return switch (call.method) {
              'start' => startResult,
              'sample' => <Object?>[sampleBeat, 0.5, 1.0],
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

    test('captures only while someone holds it', () {
      fakeAsync((async) {
        AudioRhythm.stopDelay = Duration.zero;
        final reader = AudioRhythmReader();
        expect(reader.read(), same(RhythmSample.silent));
        AudioRhythm.acquire();
        AudioRhythm.acquire();
        async.flushMicrotasks();
        expect(calls, ['start']);

        async.elapse(const Duration(milliseconds: 40));
        final reading = reader.read();
        expect(reading.beat, 0.7);
        expect(reading.energy, 0.5);
        expect(reading.live, isTrue);
        expect(calls.where((c) => c == 'sample'), isNotEmpty);

        AudioRhythm.release();
        async.flushMicrotasks();
        expect(calls, isNot(contains('stop')));
        AudioRhythm.release();
        async.flushMicrotasks();
        expect(calls.last, 'stop');
        final samples = calls.where((c) => c == 'sample').length;
        async.elapse(const Duration(milliseconds: 200));
        expect(calls.where((c) => c == 'sample').length, samples);
        expect(reader.read(), same(RhythmSample.silent));
      });
    });

    test('every reader sees every beat once', () {
      fakeAsync((async) {
        final a = AudioRhythmReader();
        final b = AudioRhythmReader();
        AudioRhythm.acquire();
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 40));
        expect(a.read().beat, 0.7);
        expect(b.read().beat, 0.7);
        sampleBeat = 0;
        async.elapse(const Duration(milliseconds: 40));
        expect(a.read().beat, 0);
        expect(b.read().beat, 0);
        AudioRhythm.release();
        async.elapse(AudioRhythm.stopDelay);
      });
    });

    test('a short pause keeps capture running', () {
      fakeAsync((async) {
        AudioRhythm.acquire();
        async.flushMicrotasks();
        AudioRhythm.release();
        async.elapse(const Duration(seconds: 1));
        AudioRhythm.acquire();
        async.elapse(const Duration(seconds: 5));
        expect(calls.where((c) => c == 'start' || c == 'stop'), ['start']);
        AudioRhythm.release();
        async.elapse(AudioRhythm.stopDelay);
        expect(calls.last, 'stop');
      });
    });

    test('gives up quietly where capture is not available', () {
      fakeAsync((async) {
        startResult = false;
        final reader = AudioRhythmReader();
        AudioRhythm.acquire();
        async.flushMicrotasks();
        expect(calls, ['start']);
        expect(AudioRhythm.available, isFalse);
        async.elapse(const Duration(milliseconds: 100));
        expect(reader.read(), same(RhythmSample.silent));

        AudioRhythm.release();
        AudioRhythm.acquire();
        async.elapse(const Duration(milliseconds: 100));
        expect(calls, ['start']);
      });
    });

    test('does nothing on platforms without a source', () {
      fakeAsync((async) {
        AudioRhythm.debugSupportedOverride = false;
        AudioRhythm.acquire();
        async.elapse(const Duration(milliseconds: 100));
        expect(AudioRhythmReader().read(), same(RhythmSample.silent));
        expect(calls, isEmpty);
      });
    });
  });
}

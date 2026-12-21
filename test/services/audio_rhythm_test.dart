import 'dart:math' as math;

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
      expect(follower.zoom, lessThan(0.035));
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
      expect(softSpeed, closeTo(0.6, 0.05));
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

    setUp(() {
      calls.clear();
      startResult = true;
      AudioRhythm.debugReset();
      AudioRhythm.debugSupportedOverride = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return switch (call.method) {
              'start' => startResult,
              'sample' => <Object?>[0.7, 0.5, 1.0],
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

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('captures only while someone holds it', () async {
      expect(await AudioRhythm.sample(), same(RhythmSample.silent));
      AudioRhythm.acquire();
      AudioRhythm.acquire();
      await settle();
      expect(calls, ['start']);

      final reading = await AudioRhythm.sample();
      expect(reading.beat, 0.7);
      expect(reading.energy, 0.5);
      expect(reading.live, isTrue);

      AudioRhythm.release();
      await settle();
      expect(calls, ['start', 'sample']);
      AudioRhythm.release();
      await settle();
      expect(calls, ['start', 'sample', 'stop']);
      expect(await AudioRhythm.sample(), same(RhythmSample.silent));
    });

    test('gives up quietly where capture is not available', () async {
      startResult = false;
      AudioRhythm.acquire();
      await settle();
      expect(calls, ['start']);
      expect(await AudioRhythm.sample(), same(RhythmSample.silent));

      AudioRhythm.release();
      AudioRhythm.acquire();
      await settle();
      expect(calls, ['start']);
    });

    test('does nothing on platforms without a source', () async {
      AudioRhythm.debugSupportedOverride = false;
      AudioRhythm.acquire();
      await settle();
      expect(await AudioRhythm.sample(), same(RhythmSample.silent));
      expect(calls, isEmpty);
    });
  });
}

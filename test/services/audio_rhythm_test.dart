import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutify_app/services/audio/audio_rhythm.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RhythmFollower', () {
    const frame = Duration(microseconds: 33333);
    const beat = RhythmSample(beat: 1, energy: 0.8, live: true);
    const quiet = RhythmSample(beat: 0, energy: 0.8, live: true);

    RhythmFollower playing() {
      final follower = RhythmFollower();
      // Let the live mix ease in first.
      for (var i = 0; i < 60; i++) {
        follower.advance(frame, quiet);
      }
      expect(follower.liveMix, greaterThan(0.95));
      return follower;
    }

    double brightest(RhythmFollower follower) =>
        follower.look.lights.reduce(math.max);

    /// The brightest light after each of [frames] frames, the first with [hit].
    List<double> after(RhythmFollower follower, RhythmSample hit, int frames) =>
        [
          for (var i = 0; i < frames; i++)
            () {
              follower.advance(frame, i == 0 ? hit : quiet);
              return brightest(follower);
            }(),
        ];

    /// Beats every [gap] frames; returns the lights of every frame.
    List<List<double>> song(RhythmFollower follower, int gap, int beats) => [
      for (var i = 0; i < gap * beats; i++)
        () {
          follower.advance(frame, i % gap == 0 ? beat : quiet);
          return follower.look.lights;
        }(),
    ];

    test('stays on the plain flow without live readings', () {
      final follower = RhythmFollower();
      for (var i = 0; i < 30; i++) {
        expect(follower.advance(frame, RhythmSample.silent), 1.0);
      }
      expect(follower.liveMix, 0);
      expect(follower.look.lights, [0, 0, 0]);
      expect(follower.look.swell, 0);
    });

    test('a light opens softly and stands open on the beat', () {
      final levels = after(playing(), beat, 8);
      expect(levels.last, greaterThan(0.75));
      // Never a jump from one frame to the next: that read as flicker.
      for (var i = 1; i < levels.length; i++) {
        expect(levels[i] - levels[i - 1], lessThan(0.3));
      }
      // The readings come this much early, so it is nearly open by then.
      final onBeat = RhythmFollower.beatLead.inMicroseconds ~/ 33333;
      expect(levels[onBeat], greaterThan(0.8 * levels.last));
      expect(levels[onBeat - 3], lessThan(0.5 * levels.last));
    });

    test('a weak beat still shows clearly, but less than a strong one', () {
      const weak = RhythmSample(beat: 0.5, energy: 0.8, live: true);
      final soft = after(playing(), weak, 8).last;
      final strong = after(playing(), beat, 8).last;
      expect(soft, greaterThan(0.45));
      expect(soft, lessThan(0.75 * strong));
    });

    test('quiet passages glow less than loud ones', () {
      final follower = RhythmFollower();
      const low = RhythmSample(beat: 0, energy: 0.1, live: true);
      for (var i = 0; i < 60; i++) {
        follower.advance(frame, low);
      }
      final quietly = after(follower, beat, 8).last;
      expect(quietly, lessThan(0.85 * after(playing(), beat, 8).last));
    });

    test('the light moves on from place to place without a dark moment', () {
      for (final gap in [11, 15, 24]) {
        final lights = song(playing(), gap, 12).sublist(gap * 6);
        for (var i = 0; i < 6; i++) {
          final late = lights[i * gap + 8];
          expect(late.indexOf(late.reduce(math.max)), i % 3, reason: '$gap');
        }
        final sums = [for (final l in lights) l[0] + l[1] + l[2]];
        final least = sums.reduce(math.min);
        expect(least, greaterThan(0.6 * sums.reduce(math.max)));
      }
    });

    test('a correction right after a beat stays on the same light', () {
      final follower = playing();
      follower
        ..advance(frame, const RhythmSample(beat: 0.6, energy: 0.8, live: true))
        ..advance(frame, quiet)
        ..advance(frame, beat);
      for (var i = 0; i < 6; i++) {
        follower.advance(frame, quiet);
      }
      final lights = follower.look.lights;
      expect(lights[0], greaterThan(0.75));
      expect(lights[1], lessThan(0.15));
    });

    test('the last light sinks to a rest when the beats stop', () {
      final follower = playing();
      song(follower, 15, 6);
      final lit = brightest(follower);
      final rested = after(follower, quiet, 90).last;
      expect(rested, inExclusiveRange(0.2 * lit, 0.6 * lit));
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
      expect(loudSpeed, greaterThan(1.5));
      expect(softSpeed, closeTo(0.6, 0.05));
    });

    test('eases back to the plain flow when the music stops', () {
      final follower = RhythmFollower();
      for (var i = 0; i < 60; i++) {
        follower.advance(frame, i % 15 == 0 ? beat : quiet);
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

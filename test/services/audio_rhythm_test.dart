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

    /// Frames until the pulse is highest after one [hit].
    (int, double) peakAfter(RhythmFollower follower, RhythmSample hit) {
      var best = 0.0;
      var at = 0;
      for (var i = 0; i < 12; i++) {
        follower.advance(frame, i == 0 ? hit : quiet);
        if (follower.pulse > best) {
          best = follower.pulse;
          at = i + 1;
        }
      }
      return (at, best);
    }

    test('stays on the plain flow without live readings', () {
      final follower = RhythmFollower();
      for (var i = 0; i < 30; i++) {
        expect(follower.advance(frame, RhythmSample.silent), 1.0);
      }
      expect(follower.pulse, 0);
      expect(follower.liveMix, 0);
      expect(follower.look.lights, [0, 0, 0]);
      expect(follower.look.lift, 0);
    });

    test('a beat rises over a few frames, in time for the sound', () {
      final follower = playing();
      follower.advance(frame, beat);
      // No jump to full strength within one frame: that read as flicker.
      expect(follower.pulse, lessThan(0.35));

      final (frames, peak) = peakAfter(playing(), beat);
      expect(peak, greaterThan(0.9));
      // The readings come this much early, so the peak meets the beat.
      expect(
        (frame * frames - RhythmFollower.beatLead).inMilliseconds.abs(),
        lessThan(50),
      );
    });

    test('a weak beat still shows clearly', () {
      const weak = RhythmSample(beat: 0.45, energy: 0.8, live: true);
      final (_, peak) = peakAfter(playing(), weak);
      expect(peak, greaterThan(0.6));
    });

    test('beats light one place after the other', () {
      final follower = playing();
      final brightest = <int>[];
      for (var i = 0; i < 4; i++) {
        for (var j = 0; j < 15; j++) {
          follower.advance(frame, j == 0 ? beat : quiet);
          if (j != 4) continue;
          final lights = follower.look.lights;
          final top = lights.reduce(math.max);
          expect(top, greaterThan(0.8));
          brightest.add(lights.indexOf(top));
          // The other places stay calm: the screen as a whole never flashes.
          expect(lights.where((l) => l > 0.5), hasLength(1));
        }
      }
      expect(brightest, [0, 1, 2, 0]);
    });

    test('a correction right after a beat stays on the same light', () {
      final follower = playing();
      follower
        ..advance(
          frame,
          const RhythmSample(beat: 0.6, energy: 0.8, live: true),
        )
        ..advance(frame, quiet)
        ..advance(frame, beat);
      for (var i = 0; i < 3; i++) {
        follower.advance(frame, quiet);
      }
      final lights = follower.look.lights;
      expect(lights[0], greaterThan(0.8));
      expect(lights[1], lessThan(0.2));
    });

    test('dims a little between beats, so that the next one stands out', () {
      final follower = playing();
      expect(follower.look.lift, lessThan(0));
      peakAfter(follower, quiet);
      for (var i = 0; i < 4; i++) {
        follower.advance(frame, i == 0 ? beat : quiet);
      }
      expect(follower.look.lift, greaterThan(0.1));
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
      expect(loudSpeed, greaterThan(1.7));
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

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutify_app/services/audio/audio_rhythm.dart';
import 'package:flutify_app/services/audio/track_rhythm.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 120 bpm track: a beat every 0.5 s, a bar every 2 s, loud from 4 s on.
Map<String, dynamic> _analysis() => {
  'bars': [
    for (var i = 0; i < 5; i++) {'start': i * 2.0, 'confidence': 0.9},
  ],
  'beats': [
    for (var i = 0; i < 20; i++)
      {'start': i * 0.5, 'duration': 0.5, 'confidence': 0.5},
  ],
  'segments': [
    {'start': 0.0, 'loudness_max': -30.0},
    {'start': 4.0, 'loudness_max': -6.0},
  ],
};

void main() {
  test('parses beats, downbeats and loudness', () {
    final rhythm = TrackRhythm.parse(_analysis())!;
    expect(rhythm.beatTimes.length, 20);
    expect(rhythm.beatStrengths[0], greaterThan(rhythm.beatStrengths[1]));
    expect(rhythm.energyAt(1), closeTo(0.2, 0.01));
    expect(rhythm.energyAt(5), 1);
    expect(rhythm.energyAt(-1), 0);
  });

  test('parses raw bytes and rejects analyses without beats', () {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(_analysis())));
    expect(TrackRhythm.parseBytes(bytes), isNotNull);
    expect(TrackRhythm.parse({'beats': <Object>[]}), isNull);
    expect(TrackRhythm.parse(<String, dynamic>{}), isNull);
  });

  group('very fast tracks', () {
    /// Beat numbers kept of a track at [bpm] whose bars start at beat 1 (so
    /// with a pick-up beat), its beat times varying by up to [jitter] seconds.
    List<int> kept(double bpm, {int perBar = 4, double jitter = 0}) {
      final beat = 60 / bpm;
      final random = math.Random(7);
      final starts = [
        for (var i = 0; i < 240; i++)
          1 + i * beat + (random.nextDouble() * 2 - 1) * jitter,
      ];
      final rhythm = TrackRhythm.parse({
        'bars': [
          for (var i = 1; i < 240; i += perBar) {'start': starts[i]},
        ],
        'beats': [
          for (final start in starts) {'start': start, 'confidence': 0.5},
        ],
      })!;
      return [for (final time in rhythm.beatTimes) starts.indexOf(time)];
    }

    test('light up every second beat, the downbeat first', () {
      for (final bpm in [188.0, 210.0, 240.0]) {
        final beats = kept(bpm, jitter: 0.004);
        expect(beats, [for (var i = 1; i < 240; i += 2) i], reason: '$bpm');
      }
    });

    test('in three-four time light up the downbeats', () {
      expect(kept(210, perBar: 3), [for (var i = 1; i < 240; i += 3) i]);
    });

    test('at the limit stay with one way of counting', () {
      for (final bpm in [184.0, 184.6, 185.0, 186.0]) {
        for (final jitter in [0.0, 0.002, 0.005]) {
          final beats = kept(bpm, jitter: jitter);
          var changes = 0;
          for (var i = 2; i < beats.length; i++) {
            final step = beats[i] - beats[i - 1];
            expect(step, lessThanOrEqualTo(2));
            if (step != beats[i - 1] - beats[i - 2]) changes++;
          }
          expect(changes, lessThanOrEqualTo(1), reason: '$bpm, $jitter');
        }
      }
    });

    test('just below the limit keep every beat', () {
      expect(kept(174, jitter: 0.005), [for (var i = 0; i < 240; i++) i]);
    });

    test('two entries for one beat count once, whatever the tempo', () {
      final rhythm = TrackRhythm.parse({
        'beats': [
          for (final start in [0.0, 0.5, 0.6, 1.0, 1.5])
            {'start': start, 'confidence': 0.5},
        ],
      })!;
      expect(rhythm.beatTimes, [0.0, 0.5, 1.0, 1.5]);
    });
  });

  test('reports a beat only for the stretch that contains it', () {
    final rhythm = TrackRhythm.parse(_analysis())!;
    expect(rhythm.between(4.4, 4.49).beat, 0);
    final onBeat = rhythm.between(4.49, 4.52);
    expect(onBeat.beat, greaterThan(0.45));
    expect(onBeat.live, isTrue);
    // Quiet passages pulse less than loud ones.
    expect(rhythm.between(2.49, 2.52).beat, lessThan(onBeat.beat));
  });

  group('TrackRhythmClock', () {
    test('asks for the analysis once per track', () {
      final clock = TrackRhythmClock();
      var asked = 0;
      clock.onDemand = () => asked++;
      clock.demand();
      expect(asked, 0, reason: 'no track yet');

      clock.setTrack('a');
      clock
        ..demand()
        ..demand();
      expect(asked, 1);

      clock.setTrack('b');
      clock.demand();
      expect(asked, 2);
    });

    test('stays silent while paused or without analysis', () {
      final clock = TrackRhythmClock()..setTrack('a');
      clock.updatePosition(const Duration(seconds: 1), playing: true);
      expect(clock.read(), same(RhythmSample.silent));

      clock.setRhythm('a', TrackRhythm.parse(_analysis()));
      expect(clock.hasRhythm, isTrue);
      expect(clock.read().live, isTrue);

      clock.updatePosition(const Duration(seconds: 1), playing: false);
      expect(clock.read(), same(RhythmSample.silent));
    });

    test('keeps beats across small position corrections, not seeks', () {
      final clock = TrackRhythmClock()
        ..setTrack('a')
        ..setRhythm('a', TrackRhythm.parse(_analysis()));
      clock.updatePosition(const Duration(milliseconds: 4300), playing: true);
      expect(clock.read().beat, 0);
      // The position stream jumps ahead past the beat at 4.5 s (beats come
      // RhythmFollower.beatLead early): still heard.
      clock.updatePosition(const Duration(milliseconds: 4460), playing: true);
      expect(clock.read().beat, greaterThan(0.45));

      // A seek starts over without a made-up beat for the skipped part.
      clock.updatePosition(const Duration(milliseconds: 8600), playing: true);
      expect(clock.read().beat, 0);
    });

    test('a stalled position stops the beats', () async {
      final clock = TrackRhythmClock()
        ..setTrack('a')
        ..setRhythm('a', TrackRhythm.parse(_analysis()));
      clock.updatePosition(const Duration(seconds: 1), playing: true);
      expect(clock.read().live, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      expect(clock.read(), same(RhythmSample.silent));
      clock.updatePosition(const Duration(seconds: 1), playing: true);
      expect(clock.read().live, isTrue);
    });

    test('ignores the analysis of a track that is no longer playing', () {
      final clock = TrackRhythmClock()..setTrack('b');
      clock.setRhythm('a', TrackRhythm.parse(_analysis()));
      expect(clock.hasRhythm, isFalse);
    });
  });
}

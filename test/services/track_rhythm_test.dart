import 'dart:convert';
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

    test('ignores the analysis of a track that is no longer playing', () {
      final clock = TrackRhythmClock()..setTrack('b');
      clock.setRhythm('a', TrackRhythm.parse(_analysis()));
      expect(clock.hasRhythm, isFalse);
    });
  });
}

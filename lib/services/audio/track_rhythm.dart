import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../playplay/playplay_native_ffi.dart';
import 'audio_rhythm.dart';

/// Beat grid and loudness curve of one track, from Spotify's audio analysis
/// (the same data as the Web API's "Get Track's Audio Analysis", fetched from
/// spclient). The rhythm source wherever the playing audio itself can't be
/// read: macOS (FairPlay in WebKit), Linux (Widevine in Chrome), local files
/// on Android, and Windows systems without process loopback.
class TrackRhythm {
  /// Beat start times in seconds, ascending.
  final Float64List beatTimes;

  /// Strength of each beat, 0.45..1 (downbeats and confident beats stronger).
  final Float32List beatStrengths;

  /// Segment start times in seconds, ascending.
  final Float64List segmentTimes;

  /// Loudness of each segment relative to the track's loudest, 0..1.
  final Float32List segmentEnergies;

  TrackRhythm({
    required this.beatTimes,
    required this.beatStrengths,
    required this.segmentTimes,
    required this.segmentEnergies,
  });

  /// Faster than this (about 185 BPM), lighting up every beat would mean more
  /// than about three flashes a second, so every second beat is left out. The
  /// analysis of the audio itself keeps the same distance (rhythm_analyzer.h).
  static const double _fastGap = 0.325;

  /// A fast stretch ends only above this, so a tempo right at the limit
  /// doesn't switch back and forth.
  static const double _slowGap = 0.34;

  /// Closer together than this, two entries are the same beat.
  static const double _sameBeat = 0.2;

  /// Parses the analysis JSON; null when it has no beats.
  static TrackRhythm? parse(Map<String, dynamic> json) {
    double number(Object? v) => v is num ? v.toDouble() : 0;
    List<Map<String, dynamic>> list(String key) => [
      for (final item in json[key] as List? ?? const [])
        if (item is Map<String, dynamic>) item,
    ];

    final segments = list('segments');
    final segmentTimes = Float64List(segments.length);
    final loudness = Float64List(segments.length);
    var loudest = -60.0;
    for (var i = 0; i < segments.length; i++) {
      segmentTimes[i] = number(segments[i]['start']);
      loudness[i] = number(segments[i]['loudness_max']);
      loudest = math.max(loudest, loudness[i]);
    }
    // 30 dB below the loudest moment counts as silence.
    final segmentEnergies = Float32List(segments.length);
    for (var i = 0; i < segments.length; i++) {
      segmentEnergies[i] = ((loudness[i] - loudest + 30) / 30).clamp(0.0, 1.0);
    }

    final bars = [for (final item in list('bars')) number(item['start'])];
    final beats = list('beats');
    if (beats.isEmpty) return null;
    final all = <_Beat>[];
    var bar = 0;
    for (var i = 0; i < beats.length; i++) {
      final start = number(beats[i]['start']);
      final confidence = number(beats[i]['confidence']).clamp(0.0, 1.0);
      while (bar < bars.length && bars[bar] < start - 0.05) {
        bar++;
      }
      final downbeat = bar < bars.length && (bars[bar] - start).abs() <= 0.05;
      final strength = 0.45 + 0.35 * confidence + (downbeat ? 0.2 : 0.0);
      final beat = _Beat(start, strength.clamp(0.45, 1.0), downbeat);
      if (all.isEmpty || start - all.last.start >= _sameBeat) {
        all.add(beat);
      } else if (beat.strength > all.last.strength) {
        all.last = beat;
      }
    }
    final kept = _thinned(all);
    return TrackRhythm(
      beatTimes: Float64List.fromList([for (final b in kept) b.start]),
      beatStrengths: Float32List.fromList([for (final b in kept) b.strength]),
      segmentTimes: segmentTimes,
      segmentEnergies: segmentEnergies,
    );
  }

  /// Leaves out every second beat where the track is fast ([_fastGap]),
  /// counted from the downbeat of each bar. The tempo is the median of the
  /// gaps around a beat, never a single gap: beat times vary by a few
  /// milliseconds.
  static List<_Beat> _thinned(List<_Beat> beats) {
    if (beats.length < 3) return beats;
    final gaps = <double>[];
    for (var i = 1; i < beats.length; i++) {
      gaps.add(beats[i].start - beats[i - 1].start);
    }
    final kept = <_Beat>[];
    var fast = false;
    var inBar = 0;
    for (var i = 0; i < beats.length; i++) {
      final from = math.max(0, math.min(i - 8, gaps.length - 16));
      final around = gaps.sublist(from, math.min(gaps.length, from + 16))
        ..sort();
      final gap = around[around.length ~/ 2];
      fast = gap < (fast ? _slowGap : _fastGap);
      if (beats[i].downbeat) inBar = 0;
      final everySecond = inBar.isEven;
      inBar++;
      if (fast) {
        // In an odd bar the last beat gives way to the next downbeat.
        final beforeDownbeat = i + 1 < beats.length && beats[i + 1].downbeat;
        if (!everySecond || (beforeDownbeat && !beats[i].downbeat)) continue;
      }
      kept.add(beats[i]);
    }
    return kept;
  }

  /// Parses raw response bytes (for `compute`).
  /// Uses the pure-Rust serde parser when available to skip unused JSON fields
  /// (`pitches`, `timbre`, `tatums`, `sections`) with zero Dart GC churn.
  static TrackRhythm? parseBytes(Uint8List bytes) {
    final nativeBin = PlayPlayNativeFfi.tryParseTrackRhythmBinary(bytes);
    if (nativeBin != null) {
      if (nativeBin.isEmpty) return null;
      final decoded = _decodeNativeBinary(nativeBin);
      if (decoded != null) return decoded;
    }
    final json = jsonDecode(utf8.decode(bytes));
    return json is Map<String, dynamic> ? parse(json) : null;
  }

  static TrackRhythm? _decodeNativeBinary(Uint8List bin) {
    if (bin.lengthInBytes < 8) return null;
    final view = ByteData.sublistView(bin);
    final beatCount = view.getUint32(0, Endian.little);
    final segCount = view.getUint32(4, Endian.little);
    final expected = 8 + beatCount * 12 + segCount * 12;
    if (bin.lengthInBytes != expected) return null;

    var off = 8;
    final beatTimes = Float64List(beatCount);
    for (var i = 0; i < beatCount; i++, off += 8) {
      beatTimes[i] = view.getFloat64(off, Endian.little);
    }
    final beatStrengths = Float32List(beatCount);
    for (var i = 0; i < beatCount; i++, off += 4) {
      beatStrengths[i] = view.getFloat32(off, Endian.little);
    }
    final segmentTimes = Float64List(segCount);
    for (var i = 0; i < segCount; i++, off += 8) {
      segmentTimes[i] = view.getFloat64(off, Endian.little);
    }
    final segmentEnergies = Float32List(segCount);
    for (var i = 0; i < segCount; i++, off += 4) {
      segmentEnergies[i] = view.getFloat32(off, Endian.little);
    }
    return TrackRhythm(
      beatTimes: beatTimes,
      beatStrengths: beatStrengths,
      segmentTimes: segmentTimes,
      segmentEnergies: segmentEnergies,
    );
  }

  /// Index of the last entry of [times] at or before [t], or -1.
  static int _lastAtOrBefore(Float64List times, double t) {
    var low = 0;
    var high = times.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (times[mid] <= t) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low - 1;
  }

  /// Loudness at [t] seconds, 0..1.
  double energyAt(double t) {
    final i = _lastAtOrBefore(segmentTimes, t);
    return i < 0 ? 0.0 : segmentEnergies[i].toDouble();
  }

  /// The reading for the stretch of playback ([from], [to]] in seconds:
  /// the strongest beat starting in it, scaled down in quiet passages.
  RhythmSample between(double from, double to) {
    final energy = energyAt(to);
    var beat = 0.0;
    var i = _lastAtOrBefore(beatTimes, to);
    while (i >= 0 && beatTimes[i] > from) {
      beat = math.max(beat, beatStrengths[i].toDouble());
      i--;
    }
    if (beat > 0) beat = math.max(0.45, beat * (0.6 + 0.4 * energy));
    return RhythmSample(beat: beat, energy: energy, live: true);
  }
}

/// One beat while parsing.
class _Beat {
  final double start;
  final double strength;
  final bool downbeat;

  const _Beat(this.start, this.strength, this.downbeat);
}

/// Follows the playback position between position updates and turns a
/// [TrackRhythm] into [RhythmSample]s, read by the lyrics backgrounds about
/// 30 times a second.
///
/// The host (LyricsBackdrop) feeds it the playing track, position and
/// play state; a background calls [demand] when the audio itself gives no
/// beat, and the host then fetches the analysis (once per track).
class TrackRhythmClock {
  String? _trackId;
  TrackRhythm? _rhythm;
  bool _playing = false;
  double _anchor = 0;
  final Stopwatch _sinceAnchor = Stopwatch();
  double? _last;

  /// Time since the last position update: without updates (a stall, a
  /// track still loading) the clock stops beating instead of running on.
  final Stopwatch _sinceUpdate = Stopwatch();

  /// Called by [demand] while the current track has no analysis yet.
  VoidCallback? onDemand;
  bool _demanded = false;

  String? get trackId => _trackId;
  bool get hasRhythm => _rhythm != null;

  /// A background wants beats from the analysis (the audio gave none).
  void demand() {
    if (_demanded || _trackId == null) return;
    _demanded = true;
    onDemand?.call();
  }

  /// Whether a background asked for the analysis of the current track.
  bool get demanded => _demanded;

  void setTrack(String? trackId) {
    if (trackId == _trackId) return;
    _trackId = trackId;
    _rhythm = null;
    _demanded = false;
    _last = null;
  }

  /// Installs the analysis of [trackId] if it is still the playing track.
  void setRhythm(String trackId, TrackRhythm? rhythm) {
    if (trackId == _trackId) _rhythm = rhythm;
  }

  static final double _lead =
      RhythmFollower.beatLead.inMicroseconds / Duration.microsecondsPerSecond;

  /// Seconds into the track right now, extrapolated since the last update.
  double get _now =>
      _anchor + (_playing ? _sinceAnchor.elapsedMicroseconds / 1e6 : 0.0);

  /// [playing] should be false while buffering or loading: the position
  /// doesn't move then.
  void updatePosition(Duration position, {required bool playing}) {
    final seconds = position.inMicroseconds / 1e6;
    _sinceUpdate
      ..reset()
      ..start();
    final drift = seconds - _now;
    if (playing != _playing || drift.abs() > 0.08) {
      _anchor = seconds;
      _sinceAnchor
        ..reset()
        ..start();
    } else {
      // Small differences are jitter of the position stream; jumping on them
      // would make the beat grid stutter, so drift towards them instead.
      _anchor += 0.15 * drift;
    }
    _playing = playing;
    // Only a real seek starts over; small steps either way are handled by
    // read() without losing the beats in between.
    final last = _last;
    final ahead = seconds + _lead;
    if (last != null && (ahead < last - 0.5 || ahead > last + 1.0)) {
      _last = null;
    }
  }

  /// The beats passed since the previous call, [RhythmFollower.beatLead] ahead
  /// of the sound; [RhythmSample.silent] while paused or without analysis.
  RhythmSample read() {
    final rhythm = _rhythm;
    if (rhythm == null ||
        !_playing ||
        _sinceUpdate.elapsedMilliseconds > 1500) {
      _last = null;
      return RhythmSample.silent;
    }
    final now = _now + _lead;
    final from = _last;
    _last = math.max(now, from ?? now);
    if (from == null || now <= from || now - from > 1) {
      return RhythmSample(beat: 0, energy: rhythm.energyAt(now), live: true);
    }
    return rhythm.between(from, now);
  }
}

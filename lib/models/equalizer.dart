import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Ready-made shapes of the equalizer; [custom] is the one the user draws.
enum EqualizerPreset {
  flat([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  bassBoost([6, 5.5, 4.5, 3, 1, 0, 0, 0, 0, 0]),
  bassReducer([-6, -5.5, -4.5, -3, -1, 0, 0, 0, 0, 0]),
  trebleBoost([0, 0, 0, 0, 0, 1, 2.5, 4, 5, 5.5]),
  trebleReducer([0, 0, 0, 0, 0, -1, -2.5, -4, -5, -5.5]),
  vocal([-2, -2.5, -2, 0, 2, 3.5, 3.5, 2.5, 1, 0]),
  pop([-1, -0.5, 0, 1.5, 3, 3, 1.5, 0, -0.5, -1]),
  rock([4.5, 3.5, 2.5, 1, -0.5, -0.5, 0.5, 2, 3, 3.5]),
  hipHop([5, 4.5, 2, 2.5, -0.5, -0.5, 1, -0.5, 1.5, 2.5]),
  electronic([4, 3.5, 1, 0, -2, 1.5, 0.5, 1, 3.5, 4.5]),
  jazz([3.5, 2.5, 1, 1.5, -1.5, -1.5, 0, 1, 2.5, 3.5]),
  classical([4, 3, 2.5, 2, -1, -1, 0, 1.5, 2.5, 3.5]),
  acoustic([4.5, 4, 3, 1, 1.5, 1.5, 3, 3.5, 3, 2]),
  custom(null);

  const EqualizerPreset(this.gains);

  /// Gain of each band in dB; null for [custom].
  final List<double>? gains;
}

/// What the players get: peaking filters in a row, one per band of
/// [Equalizer.frequencies].
@immutable
class EqualizerCurve {
  /// In dB.
  final List<double> gains;

  /// Turned down by this much first (dB, 0 or less), so that raised bands
  /// don't clip.
  final double preamp;

  const EqualizerCurve({required this.gains, required this.preamp});

  Map<String, Object?> toJson() => {
    'frequencies': Equalizer.frequencies,
    'q': Equalizer.q,
    'gains': gains,
    'preamp': preamp,
  };

  @override
  bool operator ==(Object other) =>
      other is EqualizerCurve &&
      other.preamp == preamp &&
      listEquals(other.gains, gains);

  @override
  int get hashCode => Object.hash(preamp, Object.hashAll(gains));
}

/// The equalizer of this device. Stored as the nested `equalizer` object of
/// `AppPreferences`; a missing or mistyped field falls back to its default.
@immutable
class Equalizer {
  static const List<int> frequencies = [
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  /// One octave wide, so that neighbouring bands meet.
  static const double q = 1.41;
  static const double maxGain = 12;

  final bool enabled;
  final EqualizerPreset preset;

  /// Kept while a preset is chosen.
  final List<double> custom;

  const Equalizer({
    this.enabled = false,
    this.preset = EqualizerPreset.flat,
    this.custom = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  });

  static const Equalizer defaults = Equalizer();

  List<double> get gains => preset.gains ?? custom;

  /// Null while nothing is changed.
  EqualizerCurve? get curve {
    if (!enabled || gains.every((g) => g == 0)) return null;
    return EqualizerCurve(gains: gains, preamp: -_peak(gains));
  }

  Equalizer copyWith({
    bool? enabled,
    EqualizerPreset? preset,
    List<double>? custom,
  }) => Equalizer(
    enabled: enabled ?? this.enabled,
    preset: preset ?? this.preset,
    custom: custom ?? this.custom,
  );

  /// Moves one band. What is heard now is where the user starts from.
  Equalizer withBand(int band, double gain) => copyWith(
    preset: EqualizerPreset.custom,
    custom: [
      for (final (i, g) in gains.indexed)
        i == band ? gain.clamp(-maxGain, maxGain) : g,
    ],
  );

  /// How much the loudest frequency is raised, in dB; 0 if none is.
  static double _peak(List<double> gains) {
    var peak = 0.0;
    // 24 steps per octave from 20 Hz up
    for (var i = 0; i < 240; i++) {
      peak = math.max(
        peak,
        response(gains, 20 * math.pow(2, i / 24) as double),
      );
    }
    return peak;
  }

  /// What the filters do to [frequency], in dB, at a sample rate of 44.1 kHz.
  static double response(List<double> gains, double frequency) {
    const rate = 44100;
    final w = 2 * math.pi * frequency / rate;
    final s = math.pow(math.sin(w / 2), 2) as double;
    double power(double b0, double b1, double b2) =>
        math.pow(b0 + b1 + b2, 2) -
        4 * (b0 * b1 + 4 * b0 * b2 + b1 * b2) * s +
        16 * b0 * b2 * s * s;
    var sum = 0.0;
    for (final (i, gain) in gains.indexed) {
      if (gain == 0) continue;
      final a = math.pow(10, gain / 40) as double;
      final w0 = 2 * math.pi * frequencies[i] / rate;
      final alpha = math.sin(w0) / (2 * q);
      final b1 = -2 * math.cos(w0);
      sum +=
          10 *
          math.log(
            power(1 + alpha * a, b1, 1 - alpha * a) /
                power(1 + alpha / a, b1, 1 - alpha / a),
          ) /
          math.ln10;
    }
    return sum;
  }

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'preset': preset.name,
    'custom': custom,
  };

  factory Equalizer.fromJson(Object? json) {
    const d = defaults;
    if (json is! Map) return d;
    final custom = json['custom'];
    return Equalizer(
      enabled: json['enabled'] == true,
      preset: EqualizerPreset.values.asNameMap()[json['preset']] ?? d.preset,
      custom:
          custom is List &&
              custom.length == frequencies.length &&
              custom.every((g) => g is num && g.isFinite)
          ? [
              for (final g in custom.cast<num>())
                g.toDouble().clamp(-maxGain, maxGain),
            ]
          : d.custom,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Equalizer &&
      other.enabled == enabled &&
      other.preset == preset &&
      listEquals(other.custom, custom);

  @override
  int get hashCode => Object.hash(enabled, preset, Object.hashAll(custom));
}

import 'package:flutter/foundation.dart';

/// What the particles that build word-by-word lyrics look like.
enum LyricsParticleKind { specks, snow, stars, petals, bubbles, embers }

/// The particles that build word-by-word lyrics as they are sung.
///
/// Stored as a nested object; a missing or mistyped field falls back to its
/// default. Up to v0.19.503 it was one of four words, see [fromJson].
@immutable
class LyricsParticles {
  /// How densely the strokes are filled, 0 (no particles) to [maxDensity].
  final int density;
  final LyricsParticleKind kind;

  const LyricsParticles({
    this.density = 60,
    this.kind = LyricsParticleKind.specks,
  });

  static const LyricsParticles defaults = LyricsParticles();
  static const LyricsParticles off = LyricsParticles(density: 0);

  static const int maxDensity = 100;

  bool get visible => density > 0;

  LyricsParticles copyWith({int? density, LyricsParticleKind? kind}) =>
      LyricsParticles(
        density: density ?? this.density,
        kind: kind ?? this.kind,
      );

  Map<String, Object?> toJson() => {'density': density, 'kind': kind.name};

  factory LyricsParticles.fromJson(Object? json) {
    switch (json) {
      case 'off':
        return off;
      case 'few':
        return const LyricsParticles(density: 30);
      case 'many':
        return const LyricsParticles(density: maxDensity);
      case final Map<Object?, Object?> map:
        final density = map['density'];
        return LyricsParticles(
          density: density is num && density.isFinite
              ? density.round().clamp(0, maxDensity)
              : defaults.density,
          kind: LyricsParticleKind.values.firstWhere(
            (kind) => kind.name == map['kind'],
            orElse: () => defaults.kind,
          ),
        );
      default:
        return defaults;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is LyricsParticles &&
      other.density == density &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(density, kind);
}

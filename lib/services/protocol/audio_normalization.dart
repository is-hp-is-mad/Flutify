import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/rust_core.dart';
import '../../src/rust/api/protocol.dart' as rust;

/// Loudness data embedded in Spotify audio files (for volume normalization).
///
/// Source: in the Spotify private header page (0xa7 bytes) at the start of the
/// Ogg file, four consecutive little-endian float32 values from offset 144:
/// track_gain_db, track_peak, album_gain_db, album_peak (librespot
/// `NormalisationData`). The private header is stripped when written to disk
/// (standard decoders don't understand it), so the parsed result is saved to a
/// `.norm` sidecar file with the same name.
class AudioNormalization {
  final double trackGainDb;
  final double trackPeak;

  const AudioNormalization({
    required this.trackGainDb,
    required this.trackPeak,
  });

  static const int headerOffset = 144;
  static const int byteLength = 16;

  /// Sidecar file extension (same directory and file_id as the audio file).
  static const String sidecarExtension = 'norm';

  /// Player volume multiplier.
  ///
  /// Follows librespot's algorithm: gain = 10^(gain_db / 20), then limited by
  /// the peak to avoid clipping (gain × peak ≤ 1).
  /// Player volume can't exceed 1, so it only attenuates: loud tracks are
  /// turned down, quiet tracks stay as they are.
  double get volumeFactor {
    if (RustCore.ready) {
      try {
        return rust.normalizationVolumeFactor(
          trackGainDb: trackGainDb,
          trackPeak: trackPeak,
        );
      } catch (_) {}
    }
    var gain = math.pow(10, trackGainDb / 20).toDouble();
    if (trackPeak > 0 && gain * trackPeak > 1) gain = 1 / trackPeak;
    return gain.clamp(0.0, 1.0);
  }

  /// Parses from 16 bytes of data; returns null when values are clearly
  /// unreasonable (corrupted / not a Spotify file).
  static AudioNormalization? parse(Uint8List bytes) {
    if (bytes.length < byteLength) return null;
    if (RustCore.ready) {
      try {
        final info = rust.parseAudioNormalization(bytes: bytes);
        if (info == null) return null;
        return AudioNormalization(
          trackGainDb: info.trackGainDb,
          trackPeak: info.trackPeak,
        );
      } catch (_) {}
    }
    final data = ByteData.sublistView(bytes);
    final gain = data.getFloat32(0, Endian.little);
    final peak = data.getFloat32(4, Endian.little);
    if (!gain.isFinite ||
        !peak.isFinite ||
        gain.abs() > 40 ||
        peak <= 0 ||
        peak > 10) {
      return null;
    }
    return AudioNormalization(trackGainDb: gain, trackPeak: peak);
  }

  /// Reads the `.norm` file next to [audio]; returns null when missing or
  /// corrupted (older caches have no sidecar and are played unnormalized).
  static AudioNormalization? readSidecar(File audio) {
    try {
      final file = sidecarFor(audio);
      if (!file.existsSync()) return null;
      return parse(file.readAsBytesSync());
    } catch (_) {
      return null;
    }
  }

  static File sidecarFor(File audio) {
    final path = audio.path;
    final dot = path.lastIndexOf('.');
    final base = dot > path.lastIndexOf(Platform.pathSeparator)
        ? path.substring(0, dot)
        : path;
    return File('$base.$sidecarExtension');
  }
}

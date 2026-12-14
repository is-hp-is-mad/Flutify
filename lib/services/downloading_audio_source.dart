// StreamAudioSource is the only way just_audio offers for a custom byte
// source (marked experimental; watch out when upgrading just_audio).
// ignore_for_file: experimental_member_use

import 'package:just_audio/just_audio.dart';

import 'protocol/progressive_download.dart';

/// Hands a play-while-downloading [ProgressiveAudio] to just_audio.
///
/// just_audio starts a local HTTP proxy, and the player (media_kit / mpv on
/// Windows, ExoPlayer on Android) requests byte ranges with Range; parts of a
/// range not downloaded yet are returned by [ProgressiveAudio.read] once the
/// download catches up, so seeking to an undownloaded spot buffers briefly
/// instead of failing.
class DownloadingAudioSource extends StreamAudioSource {
  final ProgressiveAudio audio;

  DownloadingAudioSource(this.audio, {super.tag});

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final length = audio.length;
    final from = (start ?? 0).clamp(0, length);
    final to = (end ?? length).clamp(from, length);
    return StreamAudioResponse(
      sourceLength: length,
      contentLength: to - from,
      offset: from,
      contentType: audio.contentType,
      stream: audio.read(from, to),
    );
  }
}

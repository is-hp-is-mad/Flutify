import 'dart:io';

import '../../models/audio_playback_info.dart';
import 'audio_normalization.dart';
import 'progressive_download.dart';
import 'track_metadata.dart';
import '../../models/track_playback_exception.dart';
import '../audio/audio_engine.dart';

export 'audio_normalization.dart';
export 'progressive_download.dart' show ProgressiveAudio;
export '../../models/track_playback_exception.dart';

/// 一首「完整版全曲」的可播放音源。
///
/// 普通音源的 [stream] 为空时 [file] 是已落盘的缓存文件；非空时应按流播放，
/// 下载完成后才会写入 [file]。DRM 音源由 [emeContent] 交给对应引擎，
/// 加密文件可能仍在后台写入，完整落盘由 [downloadComplete] 标记。
class LoadedAudio {
  final AudioPlaybackInfo playbackInfo;
  final File file;
  final TrackAudioFile source;
  final int? durationMs;
  final String trackId;

  /// 文件自带的响度数据（音量均衡用）；MP3 / 旧缓存没有时为 null。
  final AudioNormalization? normalization;

  /// 边下边播的音频流（[TrackAudioSource.open] 未命中缓存时）。
  final ProgressiveAudio? stream;

  /// DRM 曲目的 EME 内容；非空时由 EME 引擎播放（[file] 是加密 fMP4，just_audio 不解）。
  final EmeTrackContent? emeContent;

  /// DRM 音源可在整首落盘前起播；此 Future 在完整下载成功后完成，失败时抛错。
  /// 为 null 时没有额外的后台下载；普通渐进流的完成信号仍是 [stream.done]。
  final Future<void>? downloadComplete;

  /// 播放方不再需要这份音源（切歌 / 登出）时调用；边下边播的下载没有其他使用者时会被取消。
  /// 可重复调用。
  final void Function()? onRelease;

  const LoadedAudio({
    this.playbackInfo = const AudioPlaybackInfo(),
    required this.file,
    required this.source,
    required this.durationMs,
    required this.trackId,
    this.normalization,
    this.stream,
    this.emeContent,
    this.downloadComplete,
    this.onRelease,
  });

  String get path => file.path;

  void release() => onRelease?.call();
}

/// 曲目音频来源抽象：PlaybackProvider 只依赖它，测试可用替身实现（不必真的联网）。
abstract class TrackAudioSource {
  /// 取得一首曲目的本地可播放文件（等整首下载完）；失败抛 [TrackPlaybackException]。
  Future<LoadedAudio> load(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  });

  /// 尽快取得可播放的音频：已缓存时与 [load] 相同；否则文件头一到就返回边下边播的
  /// [LoadedAudio.stream]。失败抛 [TrackPlaybackException]。
  Future<LoadedAudio> open(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  });

  /// 预取（失败静默，不影响当前播放）。
  Future<void> prefetch(String trackIdOrUri);
}

/// 可边下载边播放的音频字节流。
///
/// 播放器通过 [read] 按字节区间取数据：区间内尚未下载到的部分会等待下载推进。
/// 生产实现见 `http_range_audio.dart`（播客等不加密直链按 HTTP Range 读取）。
abstract class ProgressiveAudio {
  /// 可播放部分的总字节数。
  int get length;

  /// MIME 类型（`audio/ogg` / `audio/mpeg`）。
  String get contentType;

  /// 已下载比例（0~1）。
  double get progress;

  /// 下载完成（成功）或失败（抛出原始错误）。
  Future<void> get done;

  /// 读取 `[start, end)`（end 为空表示到结尾）。
  Stream<List<int>> read(int start, [int? end]);
}

import AVFoundation

/// Decode local artwork without ever starting a second media player. Muting
/// an AVPlayer or disabling its audio tracks after preparation is too late
/// to isolate the song's WebKit audio session.
actor CanvasFrameReader {
  private let asset: AVURLAsset
  private var reader: AVAssetReader?
  private var output: AVAssetReaderTrackOutput?
  private var pending: CMSampleBuffer?
  private var firstPTS = 0.0
  private var loopStart = 0.0
  private var duration = 0.0

  static var pixelBufferAttributes: [String: Any] {
    [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferIOSurfacePropertiesKey as String: [:],
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ]
  }

  init(url: URL) {
    asset = AVURLAsset(url: url)
  }

  private func startLoop() async throws {
    guard let video = try await asset.loadTracks(withMediaType: .video).first else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let range = try await video.load(.timeRange)
    try Task.checkCancellation()
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: video, outputSettings: Self.pixelBufferAttributes)
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { throw AVError(.decoderNotFound) }
    reader.add(output)
    guard reader.startReading(), let first = output.copyNextSampleBuffer() else {
      throw reader.error ?? CocoaError(.fileReadCorruptFile)
    }
    // Fragmented MP4 can have an empty interval before the first picture.
    duration = (range.end - first.presentationTimeStamp).seconds
    guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
    self.reader = reader
    self.output = output
    pending = first
    firstPTS = first.presentationTimeStamp.seconds
  }

  /// The texture polls at 30 Hz. Keep one frame ahead and follow the video's
  /// timestamps even for variable-rate clips or a nonzero first timestamp.
  func frame(at time: TimeInterval) async throws -> CVPixelBuffer? {
    if reader == nil {
      try await startLoop()
    } else if time - loopStart >= duration {
      loopStart += floor((time - loopStart) / duration) * duration
      try await startLoop()
    }

    var frame: CVPixelBuffer?
    while let sample = pending, sample.presentationTimeStamp.seconds - firstPTS <= time - loopStart {
      try Task.checkCancellation()
      frame = sample.imageBuffer
      pending = output?.copyNextSampleBuffer()
    }
    if reader?.status == .failed {
      throw reader?.error ?? CocoaError(.fileReadCorruptFile)
    }
    return frame
  }
}

import AVFoundation
import Flutter
import UIKit

/// Mirrors the macOS texture channel. Watch feed audio is managed separately.
///
/// Nothing here may use AVPlayer, not even a muted one: it would take part in
/// this app's own audio session, while the song plays in WebKit's process.
final class MotionVideoChannel {
  private let textures: FlutterTextureRegistry
  private let channel: FlutterMethodChannel
  private let cacheDir: URL
  private var videos: [Int64: IOSMotionVideo] = [:]

  init(registrar: FlutterPluginRegistrar) {
    self.textures = registrar.textures()
    self.channel = FlutterMethodChannel(
      name: "com.flutify/motion_video",
      binaryMessenger: registrar.messenger()
    )
    self.cacheDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("flutify_motion_video", isDirectory: true)
    // Clips left behind when the system ended the app last time.
    try? FileManager.default.removeItem(at: cacheDir)

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "create":
        let bytes = (args?["bytes"] as? FlutterStandardTypedData)?.data
        let urlString = args?["url"] as? String
        let playing = (args?["playing"] as? Bool) ?? true
        if (bytes == nil || bytes!.isEmpty) && (urlString == nil || urlString!.isEmpty) {
          result(FlutterError(code: "motion_video_args", message: "create requires bytes or url", details: nil))
          return
        }
        do {
          let id = try self.create(bytes: bytes, urlString: urlString, playing: playing)
          result(id)
        } catch {
          result(FlutterError(code: "motion_video", message: error.localizedDescription, details: nil))
        }
      case "setPlaying":
        if let id = (args?["id"] as? NSNumber)?.int64Value {
          let playing = (args?["playing"] as? Bool) ?? true
          self.videos[id]?.setPlaying(playing)
        }
        result(nil)
      case "dispose":
        if let id = (args?["id"] as? NSNumber)?.int64Value {
          self.videos.removeValue(forKey: id)?.release()
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func create(bytes: Data?, urlString: String?, playing: Bool) throws -> Int64 {
    let mediaUrl: URL
    let tempFile: URL?
    if let bytes = bytes, !bytes.isEmpty {
      try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
      let file = cacheDir.appendingPathComponent("\(UUID().uuidString).mp4")
      try bytes.write(to: file, options: .atomic)
      mediaUrl = file
      tempFile = file
    } else if let urlString = urlString, let parsed = URL(string: urlString),
              parsed.scheme == "https", parsed.host != nil {
      mediaUrl = parsed
      tempFile = nil
    } else {
      throw NSError(domain: "MotionVideo", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid media source"])
    }

    let video = IOSMotionVideo(
      mediaUrl: mediaUrl,
      tempFile: tempFile,
      cacheDir: cacheDir,
      playing: playing,
      textures: textures,
      channel: channel
    )
    let id = textures.register(video)
    videos[id] = video
    video.start(id: id)
    return id
  }

  deinit {
    for video in videos.values {
      video.release()
    }
    videos.removeAll()
  }
}

private final class IOSMotionVideo: NSObject, FlutterTexture {
  /// The same limit as CanvasService in Dart: these are the same clips.
  private static let maxBytes: Int64 = 12 * 1024 * 1024
  private var frameReader: CanvasFrameReader?
  private let remoteUrl: URL?
  private var download: URLSessionDownloadTask?
  private let cacheDir: URL
  private var frameTask: Task<Void, Never>?
  private var elapsed: TimeInterval = 0
  private var lastTick: TimeInterval?
  private var tempFile: URL?
  private weak var textures: FlutterTextureRegistry?
  private weak var channel: FlutterMethodChannel?
  private let bufferLock = NSLock()
  private var latestBuffer: CVPixelBuffer?
  private var textureId: Int64 = -1
  private var wantPlaying: Bool
  private var sentReady = false
  private var reportedSize: CGSize = .zero
  private var timer: Timer?
  private var released = false

  init(
    mediaUrl: URL,
    tempFile: URL?,
    cacheDir: URL,
    playing: Bool,
    textures: FlutterTextureRegistry,
    channel: FlutterMethodChannel
  ) {
    if mediaUrl.isFileURL {
      frameReader = CanvasFrameReader(url: mediaUrl)
      remoteUrl = nil
    } else {
      remoteUrl = mediaUrl
    }
    self.cacheDir = cacheDir
    self.tempFile = tempFile
    self.wantPlaying = playing
    self.textures = textures
    self.channel = channel
    super.init()
  }

  func start(id: Int64) {
    guard !released else { return }
    self.textureId = id
    if wantPlaying { setPlaying(true) }
  }

  /// Fetches the clip once it has to play. The frame reader needs a local
  /// file, and these clips only last a few seconds.
  private func fetch(_ url: URL) {
    guard download == nil, frameReader == nil else { return }
    let file = cacheDir.appendingPathComponent("\(UUID().uuidString).mp4")
    let task = URLSession.shared.downloadTask(with: url) { [weak self] temporary, response, error in
      // The download is deleted as soon as this closure returns.
      var failure = error
      if let temporary, failure == nil {
        do {
          guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
          }
          let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
          guard size <= Self.maxBytes else { throw URLError(.dataLengthExceedsMaximum) }
          try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
          )
          try FileManager.default.moveItem(at: temporary, to: file)
        } catch {
          failure = error
        }
      }
      DispatchQueue.main.async {
        guard let self, !self.released else {
          try? FileManager.default.removeItem(at: file)
          return
        }
        if let failure {
          self.fail(failure.localizedDescription)
        } else {
          self.tempFile = file
          self.frameReader = CanvasFrameReader(url: file)
        }
      }
    }
    download = task
    task.resume()
  }

  private func fail(_ message: String) {
    setPlaying(false)
    channel?.invokeMethod("error", arguments: ["id": textureId, "message": message])
  }

  private func startPolling() {
    guard timer == nil else { return }
    let pollTimer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
      self?.pollFrame()
    }
    RunLoop.main.add(pollTimer, forMode: .common)
    timer = pollTimer
  }

  private func pollFrame() {
    // Never queue up decode work if the device falls behind.
    guard !released, wantPlaying, let frameReader, frameTask == nil else { return }
    let now = CACurrentMediaTime()
    if let lastTick { elapsed += min(now - lastTick, 0.1) }
    lastTick = now
    frameTask = Task { @MainActor [weak self, elapsed] in
      defer { self?.frameTask = nil }
      do {
        let frame = try await frameReader.frame(at: elapsed)
        guard let self, !self.released, self.wantPlaying, let frame else { return }
        self.publish(frame)
      } catch {
        guard let self, !self.released else { return }
        self.fail(error.localizedDescription)
      }
    }
  }

  private func publish(_ pixelBuffer: CVPixelBuffer) {
    bufferLock.lock()
    latestBuffer = pixelBuffer
    bufferLock.unlock()

    let w = CVPixelBufferGetWidth(pixelBuffer)
    let h = CVPixelBufferGetHeight(pixelBuffer)
    if w > 0 && h > 0 {
      let size = CGSize(width: w, height: h)
      if size != reportedSize {
        reportedSize = size
        channel?.invokeMethod(
          "size",
          arguments: ["id": textureId, "width": Double(w), "height": Double(h)]
        )
      }
    }

    textures?.textureFrameAvailable(textureId)

    if !sentReady {
      sentReady = true
      channel?.invokeMethod("ready", arguments: ["id": textureId])
    }
  }

  func setPlaying(_ playing: Bool) {
    guard !released else { return }
    wantPlaying = playing
    if playing {
      if let remoteUrl { fetch(remoteUrl) }
      startPolling()
    } else {
      timer?.invalidate()
      timer = nil
      lastTick = nil
    }
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    bufferLock.lock()
    defer { bufferLock.unlock() }
    guard let buf = latestBuffer else { return nil }
    return Unmanaged.passRetained(buf)
  }

  func release() {
    guard !released else { return }
    released = true
    timer?.invalidate()
    timer = nil
    download?.cancel()
    frameTask?.cancel()
    if textureId >= 0 {
      textures?.unregisterTexture(textureId)
    }
    bufferLock.lock()
    latestBuffer = nil
    bufferLock.unlock()
    if let file = tempFile {
      try? FileManager.default.removeItem(at: file)
    }
  }
}

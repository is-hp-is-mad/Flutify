import AVFoundation
import Flutter
import UIKit

/// Mirrors the macOS texture channel. Watch feed audio is managed separately.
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
  private let output: AVPlayerItemVideoOutput
  private let item: AVPlayerItem
  private let player: AVPlayer
  private let tempFile: URL?
  private weak var textures: FlutterTextureRegistry?
  private weak var channel: FlutterMethodChannel?
  private let bufferLock = NSLock()
  private var latestBuffer: CVPixelBuffer?
  private var textureId: Int64 = -1
  private var wantPlaying: Bool
  private var sentReady = false
  private var reportedSize: CGSize = .zero
  private var timer: Timer?
  private var statusObserver: NSKeyValueObservation?
  private var endObserver: NSObjectProtocol?
  private var released = false

  init(
    mediaUrl: URL,
    tempFile: URL?,
    playing: Bool,
    textures: FlutterTextureRegistry,
    channel: FlutterMethodChannel
  ) {
    let attrs: [String: Any] = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferIOSurfacePropertiesKey as String: [:],
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ]
    self.output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
    let asset = AVURLAsset(url: mediaUrl)
    self.item = AVPlayerItem(asset: asset)
    self.item.add(self.output)
    self.player = AVPlayer(playerItem: self.item)
    self.player.allowsExternalPlayback = false
    self.player.isMuted = true
    self.player.volume = 0
    self.player.actionAtItemEnd = .none
    // Looping artwork is decoration: it must not keep the screen on.
    self.player.preventsDisplaySleepDuringVideoPlayback = false
    self.tempFile = tempFile
    self.wantPlaying = playing
    self.textures = textures
    self.channel = channel
    super.init()
  }

  func start(id: Int64) {
    guard !released else { return }
    self.textureId = id

    endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] _ in
      guard let self = self, !self.released else { return }
      let start = self.item.seekableTimeRanges.first?.timeRangeValue.start ?? .zero
      self.player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
        DispatchQueue.main.async {
          self?.playIfReady()
        }
      }
    }

    statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      DispatchQueue.main.async {
        guard let self = self, !self.released else { return }
        switch item.status {
        case .readyToPlay:
          self.playIfReady()
        case .failed:
          self.channel?.invokeMethod(
            "error",
            arguments: ["id": self.textureId, "message": item.error?.localizedDescription ?? "AVPlayer failed"]
          )
        default:
          break
        }
      }
    }

    if wantPlaying { setPlaying(true) }
  }

  /// Starts the clip once it has loaded, with its own sound track switched
  /// off. A muted sound track still joins the app's audio session, where it
  /// can interrupt the song that WebKit is playing.
  private func playIfReady() {
    guard !released, wantPlaying, item.status == .readyToPlay else { return }
    for track in item.tracks where track.assetTrack?.mediaType == .audio {
      track.isEnabled = false
    }
    player.play()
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
    guard !released else { return }
    let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
    guard itemTime.isValid, output.hasNewPixelBuffer(forItemTime: itemTime),
          let pixelBuffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil)
    else {
      return
    }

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
      startPolling()
      playIfReady()
    } else {
      timer?.invalidate()
      timer = nil
      player.pause()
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
    statusObserver?.invalidate()
    statusObserver = nil
    if let obs = endObserver {
      NotificationCenter.default.removeObserver(obs)
      endObserver = nil
    }
    player.pause()
    item.remove(output)
    player.replaceCurrentItem(with: nil)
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

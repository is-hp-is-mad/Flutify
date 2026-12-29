import Cocoa
import FlutterMacOS
import MediaPlayer

/// macOS system media controls (Now Playing + keyboard media keys / Control
/// Center / Touch Bar).
///
/// MethodChannel `flutify/media_controls`, with the same protocol as the
/// Windows SMTC side
/// (Dart side: lib/services/media_controls/macos_media_controls.dart):
///   Dart → native: setTrack({title, artist, album, artUrl, durationMs} | null),
///               setPlayback({playing, buffering, positionMs, canNext, canPrevious})
///   Native → Dart: button("play" | "pause" | "toggle" | "next" | "previous"),
///               seek(ms)
///
/// The system extrapolates progress from rate + elapsedTime, so Dart does not
/// need to write back the timeline periodically.
final class MediaControlsChannel: NSObject {
  static let channelName = "flutify/media_controls"

  /// Holds the singleton: the method call handler only keeps a weak
  /// reference, so keep it alive here.
  static var shared: MediaControlsChannel?

  private let channel: FlutterMethodChannel

  private var title = ""
  private var artist = ""
  private var album = ""
  private var artUrl = ""
  private var durationMs = 0
  private var positionMs = 0
  private var positionUpdatedAt = ProcessInfo.processInfo.systemUptime
  private var playing = false
  private var buffering = false
  private var loadedArtworkUrl = ""

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    let handler = MediaControlsChannel(channel: channel)
    handler.installRemoteCommands()
    channel.setMethodCallHandler(handler.handle)
    let model = NowPlayingModel.shared
    model.onButton = { [weak channel] in channel?.invokeMethod("button", arguments: $0) }
    model.onSeek = { [weak channel] in channel?.invokeMethod("seek", arguments: Int($0 * 1000)) }
    shared = handler
  }

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "setTrack":
      setTrack(call.arguments as? [String: Any])
      result(nil)
    case "setPlayback":
      setPlayback(call.arguments as? [String: Any])
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Now Playing

  private func setTrack(_ args: [String: Any]?) {
    guard let args = args else {
      title = ""
      artist = ""
      album = ""
      artUrl = ""
      durationMs = 0
      positionMs = 0
      positionUpdatedAt = ProcessInfo.processInfo.systemUptime
      loadedArtworkUrl = ""
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      MPNowPlayingInfoCenter.default().playbackState = .stopped
      setCommandsEnabled(false)
      NowPlayingModel.shared.setTrack(title: "", artist: "", duration: 0)
      return
    }
    title = args["title"] as? String ?? ""
    artist = args["artist"] as? String ?? ""
    album = args["album"] as? String ?? ""
    artUrl = args["artUrl"] as? String ?? ""
    durationMs = (args["durationMs"] as? NSNumber)?.intValue ?? 0
    positionMs = 0
    positionUpdatedAt = ProcessInfo.processInfo.systemUptime
    // When the same track's metadata is resent (e.g. the engine filled in the
    // duration), keep the artwork: reuse it if already loaded / cached, so
    // the Control Center artwork does not vanish while waiting on the network
    if artUrl.isEmpty || NowPlayingArtworkStore.image(for: artUrl) == nil {
      loadedArtworkUrl = ""
    } else {
      loadedArtworkUrl = artUrl
    }
    setCommandsEnabled(true)
    NowPlayingModel.shared.setTrack(
      title: title, artist: artist, duration: Double(durationMs) / 1000)
    updateNowPlayingInfo()
    loadArtwork()
  }

  private func setCommandsEnabled(_ enabled: Bool) {
    let commandCenter = MPRemoteCommandCenter.shared()
    commandCenter.playCommand.isEnabled = enabled
    commandCenter.pauseCommand.isEnabled = enabled
    commandCenter.togglePlayPauseCommand.isEnabled = enabled
    commandCenter.nextTrackCommand.isEnabled = enabled
    commandCenter.previousTrackCommand.isEnabled = enabled
    commandCenter.changePlaybackPositionCommand.isEnabled = enabled
  }

  private func setPlayback(_ args: [String: Any]?) {
    playing = args?["playing"] as? Bool ?? false
    buffering = args?["buffering"] as? Bool ?? false
    positionMs = (args?["positionMs"] as? NSNumber)?.intValue ?? 0
    positionUpdatedAt = ProcessInfo.processInfo.systemUptime

    let commandCenter = MPRemoteCommandCenter.shared()
    commandCenter.nextTrackCommand.isEnabled = args?["canNext"] as? Bool ?? true
    commandCenter.previousTrackCommand.isEnabled = args?["canPrevious"] as? Bool ?? true

    NowPlayingModel.shared.setPlayback(
      playing: playing, buffering: buffering, position: Double(positionMs) / 1000,
      canNext: commandCenter.nextTrackCommand.isEnabled,
      canPrevious: commandCenter.previousTrackCommand.isEnabled)

    let center = MPNowPlayingInfoCenter.default()
    center.playbackState = buffering ? .interrupted : (playing ? .playing : .paused)
    updateNowPlayingInfo()
  }

  /// Rebuilds the nowPlayingInfo dictionary (assigned as a whole so the
  /// system incrementally refreshes the visible metadata).
  private func updateNowPlayingInfo() {
    let elapsed = max(0, ProcessInfo.processInfo.systemUptime - positionUpdatedAt)
    let position = Double(positionMs) / 1000.0 + ((playing && !buffering) ? elapsed : 0)
    let duration = Double(durationMs) / 1000.0
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: title,
      MPMediaItemPropertyArtist: artist,
      MPMediaItemPropertyAlbumTitle: album,
      MPMediaItemPropertyPlaybackDuration: Double(durationMs) / 1000.0,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: duration > 0 ? min(position, duration) : position,
      // Rate is 0 while buffering, so the system does not advance the clock
      MPNowPlayingInfoPropertyPlaybackRate: (playing && !buffering) ? 1.0 : 0.0,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
    ]
    if let artwork = artworkImage() {
      info[MPMediaItemPropertyArtwork] = artwork
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    NowPlayingModel.shared.setArtwork(NowPlayingArtworkStore.image(for: loadedArtworkUrl))
  }

  // MARK: - Artwork

  private func artworkImage() -> MPMediaItemArtwork? {
    NowPlayingArtworkStore.image(for: loadedArtworkUrl).map { image in
      MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
  }

  /// Artwork may be an http(s) URL: fetch it once asynchronously and write it
  /// only if it still matches the current track.
  private func loadArtwork() {
    let url = artUrl
    guard !url.isEmpty, url != loadedArtworkUrl, let remote = URL(string: url) else { return }
    URLSession.shared.dataTask(with: remote) { data, _, _ in
      guard let data = data, let image = NSImage(data: data) else { return }
      DispatchQueue.main.async { [weak self] in
        guard let self = self, self.artUrl == url else { return }
        NowPlayingArtworkStore.store(image, for: url)
        self.loadedArtworkUrl = url
        self.updateNowPlayingInfo()
      }
    }.resume()
  }

  // MARK: - Media keys / remote commands

  private func installRemoteCommands() {
    let commandCenter = MPRemoteCommandCenter.shared()
    bind(commandCenter.playCommand, button: "play")
    bind(commandCenter.pauseCommand, button: "pause")
    bind(commandCenter.togglePlayPauseCommand, button: "toggle")
    bind(commandCenter.nextTrackCommand, button: "next")
    bind(commandCenter.previousTrackCommand, button: "previous")

    commandCenter.changePlaybackPositionCommand.isEnabled = true
    commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let self = self, let positionEvent = event as? MPChangePlaybackPositionCommandEvent
      else { return .commandFailed }
      self.channel.invokeMethod("seek", arguments: Int(positionEvent.positionTime * 1000))
      return .success
    }
  }

  private func bind(_ command: MPRemoteCommand, button: String) {
    command.isEnabled = true
    command.addTarget { [weak self] _ in
      self?.channel.invokeMethod("button", arguments: button)
      return .success
    }
  }

  deinit {
    let commandCenter = MPRemoteCommandCenter.shared()
    commandCenter.playCommand.removeTarget(nil)
    commandCenter.pauseCommand.removeTarget(nil)
    commandCenter.togglePlayPauseCommand.removeTarget(nil)
    commandCenter.nextTrackCommand.removeTarget(nil)
    commandCenter.previousTrackCommand.removeTarget(nil)
    commandCenter.changePlaybackPositionCommand.removeTarget(nil)
  }
}

/// Artwork cache: each URL is decoded only once (reused when nowPlayingInfo
/// is rewritten as a whole frequently).
private enum NowPlayingArtworkStore {
  private static var images: [String: NSImage] = [:]

  static func store(_ image: NSImage, for url: String) {
    if images.count > 64 { images.removeAll() }
    images[url] = image
  }

  static func image(for url: String) -> NSImage? {
    url.isEmpty ? nil : images[url]
  }
}

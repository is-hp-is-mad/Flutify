import Cocoa
import Combine

/// What is playing, for the parts of macOS that Flutify draws itself (Dock
/// menu, menu bar player). [MediaControlsChannel] fills it with the same data
/// it gives to Control Center, and buttons go back through the same path as
/// the media keys.
///
/// No Flutter in here, so tool/test_macos_menu_bar_player.swift can compile the
/// player on its own.
final class NowPlayingModel: ObservableObject {
  static let shared = NowPlayingModel()

  @Published private(set) var title = ""
  @Published private(set) var artist = ""
  @Published private(set) var artwork: NSImage?
  @Published private(set) var duration: TimeInterval = 0
  @Published private(set) var playing = false
  @Published private(set) var buffering = false
  @Published private(set) var canNext = false
  @Published private(set) var canPrevious = false
  @Published private var position: TimeInterval = 0

  /// `systemUptime` at which [position] was true.
  private var positionUpdatedAt = ProcessInfo.processInfo.systemUptime

  /// "toggle" / "next" / "previous", and seeking in seconds.
  var onButton: ((String) -> Void)?
  var onSeek: ((TimeInterval) -> Void)?

  var hasTrack: Bool { !title.isEmpty }

  func setTrack(title: String, artist: String, duration: TimeInterval) {
    self.title = title
    self.artist = artist
    self.duration = max(0, duration)
    if title.isEmpty {
      artwork = nil
      playing = false
      buffering = false
      setPosition(0)
    }
  }

  func setArtwork(_ image: NSImage?) {
    if artwork !== image { artwork = image }
  }

  func setPlayback(
    playing: Bool, buffering: Bool, position: TimeInterval, canNext: Bool, canPrevious: Bool
  ) {
    self.playing = playing
    self.buffering = buffering
    self.canNext = canNext
    self.canPrevious = canPrevious
    setPosition(position)
  }

  /// The position now, moving on by itself while sound is playing.
  var currentPosition: TimeInterval {
    let elapsed = ProcessInfo.processInfo.systemUptime - positionUpdatedAt
    let value = position + (playing && !buffering ? max(0, elapsed) : 0)
    return duration > 0 ? min(value, duration) : value
  }

  func press(_ button: String) { onButton?(button) }

  func seek(to seconds: TimeInterval) {
    // Shown right away; the next playback update confirms it
    setPosition(seconds)
    onSeek?(seconds)
  }

  private func setPosition(_ value: TimeInterval) {
    positionUpdatedAt = ProcessInfo.processInfo.systemUptime
    position = value
  }
}

import AppIntents

/// Actions for Shortcuts, Siri and the widget buttons.
///
/// The system runs them in the app's process. Those that need the app's own
/// screen or have to start playback open the app; pause, next and previous work
/// from the background, where the app is alive as long as it is playing.
@available(iOS 16.0, macOS 13.0, *)
enum IntentCommands {
  /// Set by the app, used on the main thread only. It stays nil in the widget
  /// extension, which only needs the types to put them on its buttons.
  static var run: ((String, _ opensApp: Bool) -> Void)?
  /// Plays a row of the "up next" list; the track id tells whether that row
  /// still holds the same track.
  static var playQueueItem: ((_ index: Int, _ id: String, _ opensApp: Bool) -> Void)?
}

@available(iOS 16.0, macOS 13.0, *)
struct ResumePlaybackIntent: AppIntent {
  static var title: LocalizedStringResource = "Resume"
  static var description = IntentDescription("Opens Flutify and continues playing.")
  static var openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    IntentCommands.run?("resume", true)
    return .result()
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct TogglePlaybackIntent: AppIntent {
  static var title: LocalizedStringResource = "Play or Pause"
  static var description = IntentDescription("Pauses or continues while Flutify is running.")

  @MainActor func perform() async throws -> some IntentResult {
    IntentCommands.run?("toggle", false)
    return .result()
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct NextTrackIntent: AppIntent {
  static var title: LocalizedStringResource = "Next Track"
  static var description = IntentDescription("Skips to the next track while Flutify is running.")

  @MainActor func perform() async throws -> some IntentResult {
    IntentCommands.run?("next", false)
    return .result()
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct PreviousTrackIntent: AppIntent {
  static var title: LocalizedStringResource = "Previous Track"
  static var description = IntentDescription("Goes back a track while Flutify is running.")

  @MainActor func perform() async throws -> some IntentResult {
    IntentCommands.run?("previous", false)
    return .result()
  }
}

// Runs a widget button in the app instead of in the widget extension
@available(iOS 17.0, macOS 14.0, *)
extension TogglePlaybackIntent: AudioPlaybackIntent {}
@available(iOS 17.0, macOS 14.0, *)
extension NextTrackIntent: AudioPlaybackIntent {}
@available(iOS 17.0, macOS 14.0, *)
extension PreviousTrackIntent: AudioPlaybackIntent {}

/// A row of the "up next" widget, while something plays: jumps to that track in
/// the background. Useless without the widget's list, so Shortcuts doesn't
/// offer it.
@available(iOS 17.0, macOS 14.0, *)
struct PlayQueueItemIntent: AudioPlaybackIntent {
  static var title: LocalizedStringResource = "Play from Up Next"
  static var isDiscoverable = false

  @Parameter(title: "Position") var index: Int
  @Parameter(title: "Track") var id: String

  init() {}

  init(index: Int, id: String) {
    self.index = index
    self.id = id
  }

  @MainActor func perform() async throws -> some IntentResult {
    IntentCommands.playQueueItem?(index, id, false)
    return .result()
  }
}

/// The same row while nothing plays: starting playback needs the app in front.
@available(iOS 17.0, macOS 14.0, *)
struct OpenQueueItemIntent: AppIntent {
  static var title: LocalizedStringResource = "Play from Up Next"
  static var isDiscoverable = false
  static var openAppWhenRun = true

  @Parameter(title: "Position") var index: Int
  @Parameter(title: "Track") var id: String

  init() {}

  init(index: Int, id: String) {
    self.index = index
    self.id = id
  }

  @MainActor func perform() async throws -> some IntentResult {
    IntentCommands.playQueueItem?(index, id, true)
    return .result()
  }
}

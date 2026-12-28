import AppIntents

// Only in the app, not on widget buttons

@available(iOS 16.0, *)
struct OpenLikedSongsIntent: AppIntent {
  static var title: LocalizedStringResource = "Open Liked Songs"
  static var openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    IntentCommands.run?("likedSongs", true)
    return .result()
  }
}

@available(iOS 16.0, *)
struct OpenSearchIntent: AppIntent {
  static var title: LocalizedStringResource = "Search in Flutify"
  static var openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    IntentCommands.run?("search", true)
    return .result()
  }
}

/// Ready-made shortcuts, listed in the Shortcuts app without any setup. The
/// phrases are translated in AppShortcuts.strings.
@available(iOS 16.0, *)
struct FlutifyShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ResumePlaybackIntent(),
      phrases: ["Play \(.applicationName)", "Resume \(.applicationName)"],
      shortTitle: "Resume", systemImageName: "play.fill")
    AppShortcut(
      intent: TogglePlaybackIntent(),
      phrases: ["Pause \(.applicationName)"],
      shortTitle: "Play or Pause", systemImageName: "playpause.fill")
    AppShortcut(
      intent: NextTrackIntent(),
      phrases: ["Next track in \(.applicationName)"],
      shortTitle: "Next Track", systemImageName: "forward.fill")
    AppShortcut(
      intent: PreviousTrackIntent(),
      phrases: ["Previous track in \(.applicationName)"],
      shortTitle: "Previous Track", systemImageName: "backward.fill")
    AppShortcut(
      intent: OpenLikedSongsIntent(),
      phrases: ["Open liked songs in \(.applicationName)"],
      shortTitle: "Open Liked Songs", systemImageName: "heart.fill")
    AppShortcut(
      intent: OpenSearchIntent(),
      phrases: ["Search in \(.applicationName)"],
      shortTitle: "Search in Flutify", systemImageName: "magnifyingglass")
  }
}

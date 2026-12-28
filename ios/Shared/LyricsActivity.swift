#if canImport(ActivityKit) && os(iOS)
  import ActivityKit
  import Foundation

  /// Live lyrics on the lock screen and in the Dynamic Island: what the app
  /// sends to the view in the widget extension.
  struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
      var title: String
      var artist: String
      /// The current line; empty while nothing is sung.
      var line: String
      var translation: String
      /// The piece being sung, short enough for the Dynamic Island.
      var chip: String
      var playing: Bool
      /// When the track started and will end, so that the bar moves on its own.
      var startedAt: Date
      var endsAt: Date
    }
  }
#endif

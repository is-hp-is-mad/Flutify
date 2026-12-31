import AppIntents
import SwiftUI
import WidgetKit

@main
struct FlutifyWidgets: WidgetBundle {
  var body: some Widget {
    NowPlayingWidget()
    AlbumCardWidget()
    CoverWidget()
    UpNextWidget()
    LyricsActivityWidget()
  }
}

struct NowPlayingWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "NowPlaying", provider: NowPlayingProvider()) { entry in
      NowPlayingView(entry: entry)
        .appLanguage(of: entry)
        .containerBackground(.background, for: .widget)
    }
    .configurationDisplayName("Now Playing")
    .description("The current track, with playback controls.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
  }
}

struct NowPlayingView: View {
  @Environment(\.widgetFamily) private var family
  let entry: NowPlayingEntry

  var body: some View {
    switch family {
    case .systemMedium: MediumPlayer(entry: entry)
    case .accessoryRectangular: LockScreenPlayer(entry: entry)
    default: SmallPlayer(entry: entry)
    }
  }
}

/// For all widgets: each shows the same state in its own way.
struct NowPlayingProvider: TimelineProvider {
  /// Whether the widget takes its colors from the cover.
  var colored = false

  func placeholder(in context: Context) -> NowPlayingEntry { .empty }

  /// The list of widgets shows it. Without a track, a made-up one tells the
  /// widgets apart.
  func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
    let snapshot = WidgetStore.load()
    if context.isPreview, colored, !snapshot.hasTrack {
      completion(.sample(language: snapshot.language))
    } else {
      completion(entry(snapshot, at: Date(), context))
    }
  }

  /// The app reloads the widget on every change. The second entry is for when
  /// it no longer can, because it was closed.
  func getTimeline(
    in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void
  ) {
    let now = Date()
    let snapshot = WidgetStore.load()
    var entries = [entry(snapshot, at: now, context)]
    if entries[0].snapshot.playing {
      var closed = entries[0]
      closed.date = snapshot.playingUntil
      closed.snapshot.playing = false
      entries.append(closed)
    }
    completion(Timeline(entries: entries, policy: .never))
  }

  private func entry(_ snapshot: WidgetSnapshot, at date: Date, _ context: Context)
    -> NowPlayingEntry
  {
    // The largest side a cover can have in this widget
    let size = colored ? max(context.displaySize.width, context.displaySize.height) : 112
    let cover =
      snapshot.hasTrack
      ? WidgetStore.coverFile.flatMap { NowPlayingEntry.picture($0, size: size) } : nil
    return NowPlayingEntry(
      date: date, snapshot: snapshot.shown(at: date), cover: cover,
      art: colored ? cover.flatMap(CoverArt.init) : nil)
  }
}

extension NowPlayingEntry {
  /// The same tracks as in the previews on Android.
  static func sample(language: String) -> NowPlayingEntry {
    var snapshot = WidgetSnapshot()
    snapshot.id = "sample"
    snapshot.language = language
    snapshot.title = "Midnight City"
    snapshot.artist = "M83"
    snapshot.playing = true
    snapshot.queue = [
      ("Blinding Lights", "The Weeknd"), ("Levitating", "Dua Lipa"), ("As It Was", "Harry Styles"),
      ("Heat Waves", "Glass Animals"), ("Electric Feel", "MGMT"), ("Sunset Lover", "Petit Biscuit"),
    ].map { WidgetQueueItem(id: $0.0, title: $0.0, artist: $0.1) }
    let cover = CoverArt.sampleCover
    return NowPlayingEntry(
      date: Date(), snapshot: snapshot, cover: cover, art: cover.flatMap(CoverArt.init))
  }
}

extension View {
  /// Uses the language chosen in the app, which can differ from the phone's.
  @ViewBuilder func appLanguage(of entry: NowPlayingEntry) -> some View {
    switch entry.snapshot.language {
    case "": self
    case "zh-CN": environment(\.locale, Locale(identifier: "zh-Hans"))
    case "zh-TW": environment(\.locale, Locale(identifier: "zh-Hant"))
    default: environment(\.locale, Locale(identifier: entry.snapshot.language))
    }
  }
}

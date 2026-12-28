import AppIntents
import SwiftUI
import WidgetKit

@main
struct FlutifyWidgets: WidgetBundle {
  var body: some Widget { NowPlayingWidget() }
}

struct NowPlayingWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "NowPlaying", provider: NowPlayingProvider()) { entry in
      NowPlayingView(entry: entry)
        .containerBackground(.background, for: .widget)
    }
    .configurationDisplayName("Now Playing")
    .description("The current track, with playback controls.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
  }
}

struct NowPlayingProvider: TimelineProvider {
  func placeholder(in context: Context) -> NowPlayingEntry { .empty }

  func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
    completion(entry(WidgetStore.load(), at: Date()))
  }

  /// The app reloads the widget on every change. The second entry is for when
  /// it no longer can, because it was closed.
  func getTimeline(
    in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void
  ) {
    let now = Date()
    let snapshot = WidgetStore.load()
    var entries = [entry(snapshot, at: now)]
    if entries[0].snapshot.playing {
      entries.append(entry(snapshot, at: snapshot.playingUntil))
    }
    completion(Timeline(entries: entries, policy: .never))
  }

  private func entry(_ snapshot: WidgetSnapshot, at date: Date) -> NowPlayingEntry {
    NowPlayingEntry(
      date: date, snapshot: snapshot.shown(at: date),
      cover: snapshot.hasTrack ? WidgetStore.coverFile.flatMap(NowPlayingEntry.picture) : nil)
  }
}

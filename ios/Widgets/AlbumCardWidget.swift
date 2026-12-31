import SwiftUI
import WidgetKit

/// A big cover on a background in its colors.
struct AlbumCardWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "AlbumCard", provider: NowPlayingProvider(colored: true)) { entry in
      AlbumCardView(entry: entry)
        .colored(by: entry.art)
        .appLanguage(of: entry)
        .containerBackground(for: .widget) { CoverBackdrop(art: entry.art) }
    }
    .configurationDisplayName("Album Card")
    .description("A big cover, on a background in its colors.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

struct AlbumCardView: View {
  @Environment(\.widgetFamily) private var family
  let entry: NowPlayingEntry

  var body: some View {
    switch family {
    case .systemLarge: LargeCard(entry: entry)
    case .systemMedium: MediumCard(entry: entry)
    default: SmallPlayer(entry: entry)
    }
  }
}

struct MediumCard: View {
  let entry: NowPlayingEntry

  var body: some View {
    GeometryReader { area in
      HStack(spacing: 14) {
        Cover(image: entry.cover, size: area.size.height)
        VStack(alignment: .leading, spacing: 0) {
          TrackText(snapshot: entry.snapshot, titleFont: .callout, titleLines: 2, showsContext: true)
          Spacer(minLength: 4)
          TransportRow(playing: entry.snapshot.playing, playSize: 42, skipSize: 38)
            .frame(maxWidth: 150)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      }
    }
  }
}

struct LargeCard: View {
  let entry: NowPlayingEntry

  var body: some View {
    VStack(spacing: 12) {
      GeometryReader { area in
        let size = min(area.size.width, area.size.height)
        Cover(image: entry.cover, size: size)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      TrackText(
        snapshot: entry.snapshot, titleFont: .headline, alignment: .center, showsContext: true)
      TransportRow(playing: entry.snapshot.playing, playSize: 52)
        .frame(maxWidth: 220)
    }
  }
}

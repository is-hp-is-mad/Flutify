import SwiftUI
import WidgetKit

/// The cover from edge to edge, with the track on it.
struct CoverWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Cover", provider: NowPlayingProvider(colored: true)) { entry in
      CoverView(entry: entry)
        .colored(by: entry.art)
        .appLanguage(of: entry)
        .containerBackground(for: .widget) { CoverBackdrop(art: entry.art) }
    }
    .configurationDisplayName("Cover")
    .description("The cover from edge to edge, with a play button.")
    .supportedFamilies([.systemSmall, .systemLarge])
    // The cover is content, not background: the system takes a background away
    // on a tinted home screen and in StandBy
    .contentMarginsDisabled()
  }
}

struct CoverView: View {
  @Environment(\.widgetFamily) private var family
  let entry: NowPlayingEntry

  var body: some View {
    Group {
      if family == .systemLarge {
        VStack(alignment: .leading, spacing: 10) {
          TrackText(snapshot: entry.snapshot, titleFont: .headline)
          TransportRow(playing: entry.snapshot.playing, playSize: 48)
        }
        .padding(18)
      } else {
        HStack(alignment: .bottom, spacing: 8) {
          TrackText(snapshot: entry.snapshot)
            .frame(maxWidth: .infinity, alignment: .leading)
          PlayButton(playing: entry.snapshot.playing, size: 36)
        }
        .padding(14)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    .background { picture }
  }

  @ViewBuilder private var picture: some View {
    if let art = entry.art {
      Image(decorative: art.faded, scale: 1).resizable().inOwnColors().scaledToFill()
    } else {
      Image(systemName: "music.note")
        .font(.system(size: family == .systemLarge ? 88 : 44, weight: .medium))
        .foregroundStyle(.quaternary)
        .padding(.bottom, family == .systemLarge ? 90 : 44)
    }
  }
}

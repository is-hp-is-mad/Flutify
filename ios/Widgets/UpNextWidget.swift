import SwiftUI
import WidgetKit

/// The current track and the ones after it; a tap on one plays it.
struct UpNextWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "UpNext", provider: NowPlayingProvider(colored: true)) { entry in
      UpNextView(entry: entry)
        .colored(by: entry.art)
        .appLanguage(of: entry)
        .containerBackground(for: .widget) { CoverBackdrop(art: entry.art) }
    }
    .configurationDisplayName("Up Next List")
    .description("The current track and the next ones. Tap one to play it.")
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

struct UpNextView: View {
  @Environment(\.widgetFamily) private var family
  let entry: NowPlayingEntry

  private var large: Bool { family == .systemLarge }

  var body: some View {
    VStack(alignment: .leading, spacing: large ? 12 : 6) {
      HStack(spacing: 0) {
        Cover(image: entry.cover, size: large ? 52 : 40)
        TrackText(snapshot: entry.snapshot)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 12)
        PlayButton(playing: entry.snapshot.playing, size: 38)
        if entry.snapshot.hasTrack {
          SkipButton(
            intent: NextTrackIntent(), symbol: "forward.fill", label: "Next Track", size: 36
          )
          .disabled(!entry.snapshot.playing)
        }
      }
      if entry.snapshot.hasTrack { list }
    }
    .frame(
      maxWidth: .infinity, maxHeight: .infinity,
      alignment: entry.snapshot.hasTrack ? .topLeading : .center)
  }

  @ViewBuilder private var list: some View {
    if large {
      Text("Up Next")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.bottom, -6)
    }
    if entry.snapshot.queue.isEmpty {
      Text("Nothing queued")
        .font(.footnote)
        .foregroundStyle(.secondary)
    } else {
      // As many rows as fit: widgets differ in height, and so do text sizes
      ViewThatFits(in: .vertical) {
        ForEach(Array((1...entry.snapshot.queue.count).reversed()), id: \.self) { rows($0) }
      }
    }
  }

  private func rows(_ count: Int) -> some View {
    VStack(spacing: 0) {
      ForEach(0..<count, id: \.self) { index in
        QueueRow(
          index: index, item: entry.snapshot.queue[index], playing: entry.snapshot.playing,
          height: large ? 37 : 34)
      }
    }
  }
}

/// While playing, a tap jumps to the track in the background. Otherwise the app
/// has to open first, as with the play button.
private struct QueueRow: View {
  let index: Int
  let item: WidgetQueueItem
  let playing: Bool
  let height: CGFloat

  var body: some View {
    if playing {
      Button(intent: PlayQueueItemIntent(index: index, id: item.id)) { label }
        .buttonStyle(.plain)
    } else {
      Button(intent: OpenQueueItemIntent(index: index, id: item.id)) { label }
        .buttonStyle(.plain)
    }
  }

  private var label: some View {
    HStack(spacing: 8) {
      Text(verbatim: "\(index + 1)")
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .frame(width: 18)
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: item.title)
          .font(.footnote.weight(.medium))
        if !item.artist.isEmpty {
          Text(verbatim: item.artist)
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
      }
      .lineLimit(1)
      Spacer(minLength: 0)
    }
    .frame(height: height)
    .contentShape(Rectangle())
  }
}

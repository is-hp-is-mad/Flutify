import AppIntents
import ImageIO
import SwiftUI
import WidgetKit

struct NowPlayingEntry: TimelineEntry {
  let date: Date
  let snapshot: WidgetSnapshot
  let cover: CGImage?

  static let empty = NowPlayingEntry(date: Date(), snapshot: WidgetSnapshot(), cover: nil)

  static func picture(_ url: URL) -> CGImage? {
    CGImageSourceCreateWithURL(url as CFURL, nil).flatMap {
      CGImageSourceCreateImageAtIndex($0, 0, nil)
    }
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

struct SmallPlayer: View {
  let entry: NowPlayingEntry

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top) {
        Cover(image: entry.cover, size: 68)
        Spacer(minLength: 0)
        PlayButton(playing: entry.snapshot.playing, size: 36)
      }
      Spacer(minLength: 8)
      TrackText(snapshot: entry.snapshot)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

struct MediumPlayer: View {
  let entry: NowPlayingEntry

  var body: some View {
    HStack(spacing: 16) {
      Cover(image: entry.cover, size: 112)
      VStack(alignment: .leading, spacing: 0) {
        TrackText(snapshot: entry.snapshot)
        Spacer(minLength: 8)
        HStack(spacing: 0) {
          SkipButton(intent: PreviousTrackIntent(), symbol: "backward.fill", label: "Previous Track")
          Spacer(minLength: 0)
          PlayButton(playing: entry.snapshot.playing, size: 44)
          Spacer(minLength: 0)
          SkipButton(intent: NextTrackIntent(), symbol: "forward.fill", label: "Next Track")
        }
        // Next and previous need a player that is alive
        .environment(\.isEnabled, entry.snapshot.playing)
      }
      .frame(height: 112)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct LockScreenPlayer: View {
  let entry: NowPlayingEntry

  var body: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Label {
          Text(verbatim: "Flutify")
        } icon: {
          Image(systemName: "music.note")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        TrackText(snapshot: entry.snapshot)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      PlayButton(playing: entry.snapshot.playing, size: 32)
    }
  }
}

private struct Cover: View {
  let image: CGImage?
  let size: CGFloat

  var body: some View {
    Group {
      if let image {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
      } else {
        Rectangle().fill(.quaternary)
          .overlay {
            Image(systemName: "music.note")
              .font(.system(size: size * 0.36, weight: .medium))
              .foregroundStyle(.secondary)
          }
      }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: size * 0.14, style: .continuous))
  }
}

private struct TrackText: View {
  let snapshot: WidgetSnapshot

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if snapshot.hasTrack {
        Text(verbatim: snapshot.title)
          .font(.subheadline.weight(.semibold))
        if !snapshot.artist.isEmpty {
          Text(verbatim: snapshot.artist)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      } else {
        Text("Not playing")
          .font(.subheadline.weight(.semibold))
        Text("Tap to open Flutify")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .lineLimit(1)
  }
}

/// While playing, a tap pauses in the background. Otherwise the app has to open
/// first: iOS doesn't let it start playback on its own.
private struct PlayButton: View {
  let playing: Bool
  let size: CGFloat

  var body: some View {
    Group {
      if playing {
        Button(intent: TogglePlaybackIntent()) { label("pause.fill") }
          .accessibilityLabel(Text("Pause"))
      } else {
        Button(intent: ResumePlaybackIntent()) { label("play.fill") }
          .accessibilityLabel(Text("Play"))
      }
    }
    .buttonStyle(.plain)
  }

  private func label(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(.system(size: size * 0.42, weight: .semibold))
      .foregroundStyle(.primary)
      .frame(width: size, height: size)
      .background(.quaternary, in: Circle())
      .contentShape(Circle())
  }
}

private struct SkipButton<I: AppIntent>: View {
  @Environment(\.isEnabled) private var enabled
  let intent: I
  let symbol: String
  let label: LocalizedStringKey

  var body: some View {
    Button(intent: intent) {
      Image(systemName: symbol)
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(enabled ? .primary : .tertiary)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}

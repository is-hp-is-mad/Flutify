import AppIntents
import ImageIO
import SwiftUI
import WidgetKit

struct NowPlayingEntry: TimelineEntry {
  var date: Date
  var snapshot: WidgetSnapshot
  let cover: CGImage?
  /// Only for widgets that take their colors from the cover.
  var art: CoverArt?

  static let empty = NowPlayingEntry(date: Date(), snapshot: WidgetSnapshot(), cover: nil)

  /// Read at the size it is shown in: widgets have little memory, and pictures in
  /// a Live Activity should not be larger than their view.
  static func picture(_ url: URL, size: CGFloat = 112) -> CGImage? {
    CGImageSourceCreateWithURL(url as CFURL, nil).flatMap {
      CGImageSourceCreateThumbnailAtIndex(
        $0, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: size * 3,
        ] as CFDictionary)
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
        TransportRow(playing: entry.snapshot.playing, playSize: 44)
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

struct Cover: View {
  let image: CGImage?
  let size: CGFloat

  var body: some View {
    Group {
      if let image {
        Image(decorative: image, scale: 1).resizable().inOwnColors().scaledToFill()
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

extension Image {
  /// On a tinted home screen a picture would otherwise become a plain block.
  @ViewBuilder func inOwnColors() -> some View {
    if #available(iOS 18.0, macOS 15.0, *) {
      widgetAccentedRenderingMode(.fullColor)
    } else {
      self
    }
  }
}

struct TrackText: View {
  let snapshot: WidgetSnapshot
  var titleFont = Font.subheadline
  var titleLines = 1
  var alignment = HorizontalAlignment.leading
  /// Adds the playlist or album that is playing.
  var showsContext = false

  var body: some View {
    VStack(alignment: alignment, spacing: 2) {
      if snapshot.hasTrack {
        if showsContext, !snapshot.context.isEmpty {
          Text("From \(snapshot.context)")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        Text(verbatim: snapshot.title)
          .font(titleFont.weight(.semibold))
          .lineLimit(titleLines)
        if !snapshot.artist.isEmpty {
          Text(verbatim: snapshot.artist)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      } else {
        Text("Not playing")
          .font(titleFont.weight(.semibold))
        Text("Tap to open Flutify")
          .font(.caption)
          .minimumScaleFactor(0.8)
          .foregroundStyle(.secondary)
      }
    }
    .lineLimit(1)
    .multilineTextAlignment(alignment == .center ? .center : .leading)
  }
}

/// While playing, a tap pauses in the background. Otherwise the app has to open
/// first: iOS doesn't let it start playback on its own.
struct PlayButton: View {
  @Environment(\.coverTint) private var tint
  @Environment(\.widgetRenderingMode) private var mode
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
    // A tinted home screen has one color only, so there the symbol couldn't be
    // told from a filled circle
    let filled = mode == .fullColor ? tint : nil
    return Image(systemName: symbol)
      .font(.system(size: size * 0.42, weight: .semibold))
      .foregroundStyle(filled.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
      .frame(width: size, height: size)
      .background(filled == nil ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.white), in: Circle())
      .contentShape(Circle())
  }
}

/// Next or previous. Both need a player that is alive, so turn them off unless
/// something plays.
struct SkipButton<I: AppIntent>: View {
  @Environment(\.isEnabled) private var enabled
  let intent: I
  let symbol: String
  let label: LocalizedStringKey
  var size: CGFloat = 44

  var body: some View {
    Button(intent: intent) {
      Image(systemName: symbol)
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(enabled ? .primary : .tertiary)
        .frame(width: size, height: size)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}

/// Previous, play and next, spread over the width.
struct TransportRow: View {
  let playing: Bool
  let playSize: CGFloat
  var skipSize: CGFloat = 44

  var body: some View {
    HStack(spacing: 0) {
      SkipButton(
        intent: PreviousTrackIntent(), symbol: "backward.fill", label: "Previous Track",
        size: skipSize
      )
      .disabled(!playing)
      Spacer(minLength: 0)
      PlayButton(playing: playing, size: playSize)
      Spacer(minLength: 0)
      SkipButton(
        intent: NextTrackIntent(), symbol: "forward.fill", label: "Next Track", size: skipSize
      )
      .disabled(!playing)
    }
  }
}

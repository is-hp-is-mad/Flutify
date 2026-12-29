import ActivityKit
import SwiftUI
import WidgetKit

struct LyricsActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
      LyricsLockScreen(state: context.state, stale: context.isStale)
        .padding(16)
    } dynamicIsland: { context in
      let lyrics = LyricsText(state: context.state, stale: context.isStale)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          // Clear of the round corner, and level with the text below the camera
          ActivityCover(size: 44).padding(.leading, 10).padding(.top, 16)
        }
        DynamicIslandExpandedRegion(.center) {
          lyrics.frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.bottom) {
          TrackBar(state: context.state).padding(.horizontal, 10).padding(.top, 6)
        }
      } compactLeading: {
        ActivityCover(size: 22)
      } compactTrailing: {
        // The island grows with its text and would cover the clock
        Text(verbatim: context.isStale ? "" : context.state.chip)
          .font(.caption2.weight(.semibold))
          .lineLimit(1)
          .frame(maxWidth: 72)
      } minimal: {
        Image(systemName: "music.note")
      }
    }
  }
}

private struct ActivityCover: View {
  let size: CGFloat

  var body: some View {
    Cover(
      image: WidgetStore.coverFile.flatMap { NowPlayingEntry.picture($0, size: size) }, size: size)
  }
}

struct LyricsLockScreen: View {
  let state: LyricsActivityAttributes.ContentState
  let stale: Bool

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        ActivityCover(size: 44)
        LyricsText(state: state, stale: stale)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      TrackBar(state: state)
    }
  }
}

/// The current line above the song. Without a line, or once it is out of date,
/// the song takes its place.
private struct LyricsText: View {
  let state: LyricsActivityAttributes.ContentState
  let stale: Bool

  private var line: String { stale ? "" : state.line }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: line.isEmpty ? state.title : line)
        .font(.subheadline.weight(.semibold))
        .lineLimit(2)
      Text(verbatim: detail)
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
  }

  private var detail: String {
    if line.isEmpty { return state.artist }
    if !state.translation.isEmpty { return state.translation }
    return state.artist.isEmpty ? state.title : "\(state.title) - \(state.artist)"
  }
}

/// Drawn by the system from the two times, so it moves without updates.
private struct TrackBar: View {
  let state: LyricsActivityAttributes.ContentState

  var body: some View {
    if state.playing, state.endsAt > state.startedAt {
      ProgressView(
        timerInterval: state.startedAt...state.endsAt, countsDown: false,
        label: { EmptyView() }, currentValueLabel: { EmptyView() }
      )
      .tint(.primary)
    }
  }
}

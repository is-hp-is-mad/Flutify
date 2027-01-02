import ActivityKit
import Flutter
import UIKit

/// Live lyrics on the lock screen and in the Dynamic Island (iOS 17+, off by
/// default).
///
/// A Live Activity may only be started while the app is in front, so one stays
/// for the whole session instead of one per track.
///
/// iOS limits how often it can be updated, and refuses or delays updates from an
/// app that plays audio in the background, without telling the app. Updating it
/// for each line therefore shows lines late. So every update carries as many of
/// the next lines as fit, and the view moves through them by itself, on time
/// (`LyricsActivityWidget`). New ones are sent long before those run out; if
/// none arrive, the song takes their place.
@available(iOS 17.0, *)
final class LiveLyrics {
  static let shared = LiveLyrics()

  private typealias State = LyricsActivityAttributes.ContentState

  /// A Live Activity takes 4 KB, with some of it for the system.
  private static let limit = 3600

  private var activity: Activity<LyricsActivityAttributes>?
  private var song: LyricsSong?
  private var transparent = false
  private var progress = true
  private var work: Task<Void, Never>?

  /// The lines that were sent last, as indices into those of the song.
  private var sent = 0..<0
  private var refill: Timer?

  private init() {
    // Left over from a session that was closed
    endAll()
    let center = NotificationCenter.default
    center.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.becameActive() }
    center.addObserver(
      forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.leaving() }
    center.addObserver(
      forName: UIApplication.willTerminateNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.endAll(wait: true) }
  }

  var allowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

  func update(_ args: [String: Any]?) {
    guard let args, allowed else {
      song = nil
      refill?.invalidate()
      endAll()
      return
    }
    song = LyricsSong(args)
    transparent = args["transparent"] as? Bool ?? false
    progress = args["progress"] as? Bool ?? true
    send()
  }

  private func send() {
    guard let song else { return }
    let content = content(of: song)
    if let activity, activity.activityState == .active || activity.activityState == .stale {
      // One after the other, so that an older line never arrives last
      let previous = work
      work = Task {
        await previous?.value
        await activity.update(content)
      }
    } else {
      start(content)
    }
  }

  /// What to show from now on. Also sees to it that the next lines follow.
  private func content(of song: LyricsSong) -> ActivityContent<State> {
    let now = Date()
    var state = State(
      title: song.title, artist: song.artist, playing: song.playing, startedAt: song.startedAt,
      endsAt: song.endsAt, lines: [], transparent: transparent, progress: progress)
    let used = (try? JSONEncoder().encode(state).count) ?? 0
    let window = song.window(at: now, bytes: Self.limit - used)
    state.lines = window.lines
    sent = (song.current(at: now) ?? 0)..<window.next

    refill?.invalidate()
    refill = nil
    var stale: Date?
    if song.playing {
      func time(_ line: Int) -> Date {
        line < song.lines.count
          ? song.startedAt.addingTimeInterval(Double(song.lines[line].at) / 1000) : song.endsAt
      }
      stale = max(time(window.next), now).addingTimeInterval(5)
      if window.next < song.lines.count {
        // Halfway: late enough to be worth it, early enough to be refused once
        let wait = time(sent.lowerBound + max(1, sent.count / 2)).timeIntervalSince(now)
        refill = Timer.scheduledTimer(withTimeInterval: max(1, wait), repeats: false) {
          [weak self] _ in self?.send()
        }
      }
    }
    return ActivityContent(state: state, staleDate: stale)
  }

  /// The last update that is sure to arrive: fill it up.
  private func leaving() {
    guard let song, song.playing, sent.upperBound < song.lines.count,
      let current = song.current(at: Date()), current > sent.lowerBound
    else { return }
    send()
  }

  private func start(_ content: ActivityContent<State>) {
    guard content.state.playing, UIApplication.shared.applicationState == .active else { return }
    // Swiped away or over: a new one comes the next time the app is in front
    activity = try? Activity.request(attributes: LyricsActivityAttributes(), content: content)
  }

  private func becameActive() {
    guard let song else { return }
    if !song.playing {
      endAll()
    } else {
      // Starts a new one if it was swiped away, and catches up with what iOS
      // refused in the background
      send()
    }
  }

  private func endAll(wait: Bool = false) {
    activity = nil
    // Listed right away: one started after this call stays
    let old = Activity<LyricsActivityAttributes>.activities
    if old.isEmpty { return }
    let done = DispatchSemaphore(value: 0)
    Task.detached {
      for activity in old {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
      done.signal()
    }
    if wait { _ = done.wait(timeout: .now() + 1) }
  }
}

/// Channel `flutify/lyric_bridge`, the part of it that iOS has.
enum LiveLyricsChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "flutify/lyric_bridge", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard #available(iOS 17.0, *), hasIsland else {
          result(call.method == "liveLyricsStatus" ? "unsupported" : nil)
          return
        }
        switch call.method {
        case "liveLyricsStatus":
          result(LiveLyrics.shared.allowed ? "ready" : "blocked")
        case "allowLiveLyrics":
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
          }
          result(nil)
        case "setLiveLyrics":
          LiveLyrics.shared.update(call.arguments as? [String: Any])
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  /// Some signing tools can leave the widget extension out, and with it the
  /// view.
  private static let hasIsland: Bool = {
    guard let plugins = Bundle.main.builtInPlugInsURL else { return false }
    let items = try? FileManager.default.contentsOfDirectory(
      at: plugins, includingPropertiesForKeys: nil)
    return items?.contains { $0.pathExtension == "appex" } ?? false
  }()
}

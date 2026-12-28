import ActivityKit
import Flutter
import UIKit

/// Live lyrics on the lock screen and in the Dynamic Island (iOS 17+, off by
/// default).
///
/// A Live Activity may only be started while the app is in front, so one stays
/// for the whole session instead of one per track. iOS may also refuse updates
/// from an app that plays audio in the background, without telling the app; each
/// line therefore expires, and the view then falls back to the song and its bar,
/// which need no updates.
@available(iOS 17.0, *)
final class LiveLyrics {
  static let shared = LiveLyrics()

  private typealias State = LyricsActivityAttributes.ContentState

  private var activity: Activity<LyricsActivityAttributes>?
  private var wanted: ActivityContent<State>?
  private var work: Task<Void, Never>?

  private init() {
    // Left over from a session that was closed
    endAll()
    let center = NotificationCenter.default
    center.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.becameActive() }
    center.addObserver(
      forName: UIApplication.willTerminateNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.endAll(wait: true) }
  }

  var allowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

  func update(_ args: [String: Any]?) {
    guard let args, allowed else {
      wanted = nil
      endAll()
      return
    }
    func text(_ key: String) -> String { args[key] as? String ?? "" }
    func seconds(_ key: String) -> TimeInterval {
      ((args[key] as? NSNumber)?.doubleValue ?? 0) / 1000
    }
    let playing = args["playing"] as? Bool ?? false
    let begin = Date().addingTimeInterval(-seconds("positionMs"))
    let state = State(
      title: text("title"), artist: text("artist"), line: text("lyric"),
      translation: text("translation"), chip: text("chip"), playing: playing, startedAt: begin,
      endsAt: begin.addingTimeInterval(max(1, seconds("durationMs"))))
    let content = ActivityContent(
      state: state,
      staleDate: playing ? Date().addingTimeInterval(seconds("timeoutMs")) : nil)
    wanted = content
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

  private func start(_ content: ActivityContent<State>) {
    guard content.state.playing, UIApplication.shared.applicationState == .active else { return }
    // Swiped away or over: a new one comes the next time the app is in front
    activity = try? Activity.request(attributes: LyricsActivityAttributes(), content: content)
  }

  private func becameActive() {
    guard let wanted else { return }
    if !wanted.state.playing {
      endAll()
    } else if activity == nil || activity?.activityState == .dismissed
      || activity?.activityState == .ended
    {
      start(wanted)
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

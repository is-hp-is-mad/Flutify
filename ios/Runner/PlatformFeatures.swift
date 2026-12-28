import Flutter
import UIKit
import WidgetKit

/// What Flutify offers outside its own screen: the menu on the app icon, the
/// home-screen widgets, and actions for Shortcuts and Siri.
///
/// Everything that is chosen there becomes a `flutify:` or `spotify:` link and
/// goes to Dart over `flutify/protocol`, as on the other platforms.
final class PlatformFeatures {
  static let shared = PlatformFeatures()

  private var links: FlutterMethodChannel?
  /// Chosen before Dart was ready to take it.
  private var pending: String?
  private var dartReady = false

  private let files = DispatchQueue(label: "com.flutify.widgets", qos: .utility)
  private var coverPath: String?
  private var widgetCounter = 0

  func register(messenger: FlutterBinaryMessenger) {
    let links = FlutterMethodChannel(name: "flutify/protocol", binaryMessenger: messenger)
    links.setMethodCallHandler { [weak self] call, result in
      guard call.method == "initialLink", let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.dartReady = true
      result(self.pending ?? "")
      self.pending = nil
    }
    self.links = links

    FlutterMethodChannel(name: "flutify/icon_menu", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "update", let args = call.arguments as? [String: Any] else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.updateIconMenu(args)
        result(nil)
      }

    FlutterMethodChannel(name: "flutify/widget_bridge", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "update": self?.updateWidgets(call.arguments as? [String: Any] ?? [:])
        case "clear": self?.updateWidgets([:])
        // The queue and the app's own language are only used on Android
        case "queue", "setLocale": break
        default:
          result(FlutterMethodNotImplemented)
          return
        }
        result(nil)
      }

    LiveLyricsChannel.register(messenger: messenger)

    if #available(iOS 16.0, *) {
      IntentCommands.run = { [weak self] name, opensApp in
        self?.run(name, opensApp: opensApp)
      }
    }
  }

  // MARK: Links

  func open(_ link: String) {
    guard dartReady, let links else {
      pending = link
      return
    }
    links.invokeMethod("openLink", arguments: link)
  }

  func open(_ item: UIApplicationShortcutItem) { open(item.type) }

  /// From a widget. Other addresses are not registered, so nothing else can
  /// send one.
  func open(_ contexts: Set<UIOpenURLContext>) {
    guard let url = contexts.first?.url, url.scheme == "flutify" else { return }
    open(url.absoluteString)
  }

  private func run(_ name: String, opensApp: Bool) {
    if opensApp || dartReady {
      open("flutify:\(name)")
      return
    }
    // Pause or next while nothing runs: doing it later, once the app is
    // opened, would only surprise. The widget still thought it was playing
    var snapshot = WidgetStore.load()
    snapshot.playing = false
    WidgetStore.save(snapshot)
    WidgetCenter.shared.reloadAllTimelines()
  }

  // MARK: App icon

  private static let iconMenuLimit = 4

  private func updateIconMenu(_ args: [String: Any]) {
    let commands = args["commands"] as? [[String: String]] ?? []
    let recents = args["recents"] as? [[String: String]] ?? []
    UIApplication.shared.shortcutItems = (commands + recents).prefix(Self.iconMenuLimit)
      .compactMap { entry in
        guard let link = entry["uri"], let label = entry["label"], !label.isEmpty else {
          return nil
        }
        let symbol: String
        switch link {
        case "flutify:resume": symbol = "play.fill"
        case "flutify:search": symbol = "magnifyingglass"
        case "flutify:likedSongs": symbol = "heart.fill"
        default: symbol = "music.note.list"
        }
        return UIApplicationShortcutItem(
          type: link, localizedTitle: label, localizedSubtitle: nil,
          icon: UIApplicationShortcutIcon(systemImageName: symbol))
      }
  }

  // MARK: Widgets

  private func updateWidgets(_ args: [String: Any]) {
    guard WidgetStore.folder != nil else { return }
    var snapshot = WidgetSnapshot()
    snapshot.title = args["title"] as? String ?? ""
    snapshot.artist = args["artist"] as? String ?? ""
    snapshot.playing =
      args["isPlaying"] as? Bool == true || args["isBuffering"] as? Bool == true
    snapshot.duration = (args["durationMs"] as? NSNumber)?.doubleValue ?? 0
    snapshot.duration /= 1000
    snapshot.updatedAt = Date()
    let cover = args["coverPath"] as? String
    widgetCounter += 1
    let turn = widgetCounter
    files.async { [self] in
      saveCover(cover)
      WidgetStore.save(snapshot)
      // Several updates come together on a new track: draw only the last
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
        if turn == widgetCounter { WidgetCenter.shared.reloadAllTimelines() }
      }
    }
  }

  /// A widget may use little memory, so it gets a small picture.
  private func saveCover(_ path: String?) {
    guard path != coverPath || path == nil, let file = WidgetStore.coverFile else { return }
    coverPath = path
    guard let path, let image = UIImage(contentsOfFile: path),
      let small = image.preparingThumbnail(of: fit(image.size, 360)),
      let data = small.jpegData(compressionQuality: 0.85)
    else {
      try? FileManager.default.removeItem(at: file)
      return
    }
    try? data.write(to: file, options: .atomic)
  }

  private func fit(_ size: CGSize, _ side: CGFloat) -> CGSize {
    let scale = min(1, side / max(size.width, size.height, 1))
    return CGSize(width: size.width * scale, height: size.height * scale)
  }
}

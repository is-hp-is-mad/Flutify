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

  private enum Choice {
    case link(String)
    case queueItem(index: Int, id: String)
  }

  private var links: FlutterMethodChannel?
  private var widgets: FlutterMethodChannel?
  /// Chosen before Dart was ready to take it.
  private var pending: Choice?
  private var dartReady = false

  private let files = DispatchQueue(label: "com.flutify.widgets", qos: .utility)
  private var coverPath: String?
  private var widgetCounter = 0
  private lazy var snapshot = WidgetStore.load()

  /// Before the app has a screen: a widget button can start it in the
  /// background, where there is none.
  func takeIntents() {
    guard #available(iOS 16.0, *) else { return }
    IntentCommands.run = { [weak self] name, opensApp in
      self?.run(.link("flutify:\(name)"), opensApp: opensApp)
    }
    IntentCommands.playQueueItem = { [weak self] index, id, opensApp in
      self?.run(.queueItem(index: index, id: id), opensApp: opensApp)
    }
  }

  func register(messenger: FlutterBinaryMessenger) {
    let links = FlutterMethodChannel(name: "flutify/protocol", binaryMessenger: messenger)
    links.setMethodCallHandler { [weak self] call, result in
      guard call.method == "initialLink", let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.dartReady = true
      let choice = self.pending
      self.pending = nil
      if case .link(let link) = choice {
        result(link)
        return
      }
      result("")
      if let choice { self.open(choice) }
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

    let widgets = FlutterMethodChannel(name: "flutify/widget_bridge", binaryMessenger: messenger)
    widgets.setMethodCallHandler { [weak self] call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "update":
        self?.updateWidgets(cover: args["coverPath"] as? String) { $0.apply(playback: args) }
      case "queue": self?.updateWidgets { $0.apply(queue: args) }
      case "clear": self?.updateWidgets(cover: nil) { $0.clear() }
      case "setLocale":
        let language = call.arguments as? String ?? ""
        self?.updateWidgets { $0.language = language }
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      result(nil)
    }
    self.widgets = widgets

    LiveLyricsChannel.register(messenger: messenger)
  }

  // MARK: Links

  func open(_ link: String) { open(.link(link)) }

  private func open(_ choice: Choice) {
    guard dartReady else {
      pending = choice
      return
    }
    switch choice {
    case .link(let link): links?.invokeMethod("openLink", arguments: link)
    case .queueItem(let index, let id):
      widgets?.invokeMethod("playQueueItem", arguments: ["index": index, "id": id])
    }
  }

  func open(_ item: UIApplicationShortcutItem) { open(item.type) }

  /// From a widget. Other addresses are not registered, so nothing else can
  /// send one.
  func open(_ contexts: Set<UIOpenURLContext>) {
    guard let url = contexts.first?.url, url.scheme == "flutify" else { return }
    open(url.absoluteString)
  }

  private func run(_ choice: Choice, opensApp: Bool) {
    if opensApp || dartReady {
      open(choice)
      return
    }
    // Pause or next while nothing runs: doing it later, once the app is
    // opened, would only surprise. The widget still thought it was playing.
    // All at once: the system may suspend the app as soon as this returns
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

  private func updateWidgets(cover path: String?, _ change: (inout WidgetSnapshot) -> Void) {
    files.async { [self] in saveCover(path) }
    updateWidgets(change)
  }

  private func updateWidgets(_ change: (inout WidgetSnapshot) -> Void) {
    guard WidgetStore.folder != nil else { return }
    let before = snapshot
    change(&snapshot)
    let snapshot = snapshot
    if snapshot == before { return }
    widgetCounter += 1
    let turn = widgetCounter
    files.async { [self] in
      WidgetStore.save(snapshot)
      // Several updates come together on a new track: draw only the last
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
        if turn == widgetCounter { WidgetCenter.shared.reloadAllTimelines() }
      }
    }
  }

  /// A widget may use little memory, so it gets a small picture, but one that
  /// still fills the large square cover.
  private func saveCover(_ path: String?) {
    guard path != coverPath || path == nil, let file = WidgetStore.coverFile else { return }
    coverPath = nil
    guard let path, let image = UIImage(contentsOfFile: path),
      let small = image.preparingThumbnail(of: fit(image.size, 640)),
      let data = small.jpegData(compressionQuality: 0.85)
    else {
      try? FileManager.default.removeItem(at: file)
      return
    }
    // Only once it worked: otherwise the next update tries again
    if (try? data.write(to: file, options: .atomic)) != nil { coverPath = path }
  }

  private func fit(_ size: CGSize, _ side: CGFloat) -> CGSize {
    let scale = min(1, side / max(size.width, size.height, 1))
    return CGSize(width: size.width * scale, height: size.height * scale)
  }
}

import Cocoa

/// The menu of the Dock icon: the current song, playback commands, and the
/// playlists, albums and artists that were played last. macOS adds its own
/// entries (windows, Options, Quit) below.
///
/// Texts and entries come from Dart
/// (lib/services/platform_features/icon_menu.dart).
final class DockMenu: NSObject {
  static let shared = DockMenu()

  struct Entry {
    let uri: String
    let label: String
  }

  private static let commandScheme = "flutify:"
  private static let maxTitleLength = 60

  var commands: [Entry] = []
  var recents: [Entry] = []
  var recentTitle = ""

  /// Opens a `spotify:` link in the main window.
  var onOpenLink: ((String) -> Void)?

  func update(_ arguments: [String: Any]) {
    func entries(_ key: String) -> [Entry] {
      (arguments[key] as? [[String: Any]] ?? []).compactMap { item in
        guard let uri = item["uri"] as? String, let label = item["label"] as? String else {
          return nil
        }
        return Entry(uri: uri, label: label)
      }
    }
    commands = entries("commands")
    recents = entries("recents")
    recentTitle = arguments["recentTitle"] as? String ?? ""
  }

  /// Nil when the menu is turned off, which leaves only the system's entries.
  func build(from model: NowPlayingModel = .shared) -> NSMenu? {
    guard !commands.isEmpty || !recents.isEmpty else { return nil }
    let menu = NSMenu()
    // Enabled state is decided here, not by looking for a responder
    menu.autoenablesItems = false
    if model.hasTrack {
      let song = model.artist.isEmpty ? model.title : "\(model.title) · \(model.artist)"
      menu.addItem(caption(song))
    }
    for command in commands {
      let name = String(command.uri.dropFirst(Self.commandScheme.count))
      let item = NSMenuItem(
        title: command.label, action: #selector(runCommand(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = name
      item.isEnabled =
        model.hasTrack && (name != "next" || model.canNext)
        && (name != "previous" || model.canPrevious)
      menu.addItem(item)
    }
    if !recents.isEmpty {
      if menu.numberOfItems > 0 { menu.addItem(.separator()) }
      menu.addItem(caption(recentTitle))
      for recent in recents {
        let item = NSMenuItem(
          title: shortened(recent.label), action: #selector(openRecent(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = recent.uri
        menu.addItem(item)
      }
    }
    return menu
  }

  private func caption(_ text: String) -> NSMenuItem {
    let item = NSMenuItem(title: shortened(text), action: nil, keyEquivalent: "")
    item.isEnabled = false
    return item
  }

  /// The Dock makes its menu as wide as the longest entry.
  private func shortened(_ text: String) -> String {
    text.count > Self.maxTitleLength ? text.prefix(Self.maxTitleLength - 1) + "…" : text
  }

  @objc private func runCommand(_ sender: NSMenuItem) {
    guard let name = sender.representedObject as? String else { return }
    NowPlayingModel.shared.press(name)
  }

  @objc private func openRecent(_ sender: NSMenuItem) {
    guard let uri = sender.representedObject as? String else { return }
    onOpenLink?(uri)
  }
}

import Foundation

/// What the home-screen widgets show. The app writes it and the widget
/// extension reads it, through a folder that both share (App Group).
struct WidgetSnapshot: Codable, Equatable {
  var title = ""
  var artist = ""
  var playing = false
  var duration: TimeInterval = 0
  var updatedAt = Date(timeIntervalSince1970: 0)

  var hasTrack: Bool { !title.isEmpty }

  /// The app was closed while playing if it hasn't been heard of for longer
  /// than the track takes.
  var playingUntil: Date { updatedAt.addingTimeInterval(max(duration, 60) + 60) }

  func shown(at date: Date) -> WidgetSnapshot {
    var copy = self
    if date >= playingUntil { copy.playing = false }
    return copy
  }
}

/// The folder shared by the app and its widgets.
///
/// The package is signed by each person on their own, and most tools rename
/// the App Group on the way. So the names that this signature really grants are
/// looked up first; without any, there is no folder and the widgets only show
/// their buttons.
enum WidgetStore {
  static let defaultGroup = "group.com.flutify.music"

  static let folder: URL? = {
    for group in groups {
      if let url = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group)
      {
        return url
      }
    }
    return nil
  }()

  static var coverFile: URL? { folder?.appendingPathComponent("widget-cover") }
  private static var stateFile: URL? { folder?.appendingPathComponent("widget-state.json") }

  static func load() -> WidgetSnapshot {
    guard let file = stateFile, let data = try? Data(contentsOf: file),
      let value = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    else { return WidgetSnapshot() }
    return value
  }

  static func save(_ snapshot: WidgetSnapshot) {
    guard let file = stateFile, let data = try? JSONEncoder().encode(snapshot) else { return }
    try? data.write(to: file, options: .atomic)
  }

  private static var groups: [String] {
    var found = [String]()
    // AltStore and SideStore list them here
    found += Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
    found += profileGroups
    // The ones made from ours come first; a wildcard is no usable name
    let ours = found.filter { $0.contains("com.flutify") }
    let others = found.filter { !$0.contains("com.flutify") && !$0.hasSuffix("*") }
    return ours + others + [defaultGroup]
  }

  /// The App Groups in the provisioning profile, a signed envelope around a
  /// property list.
  private static var profileGroups: [String] {
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
      let data = try? Data(contentsOf: url),
      let start = data.range(of: Data("<?xml".utf8)),
      let end = data.range(
        of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
      let plist = try? PropertyListSerialization.propertyList(
        from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil)
        as? [String: Any],
      let entitlements = plist["Entitlements"] as? [String: Any]
    else { return [] }
    return entitlements["com.apple.security.application-groups"] as? [String] ?? []
  }
}

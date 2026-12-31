import Foundation

/// One row of the "up next" list.
struct WidgetQueueItem: Codable, Equatable {
  var id = ""
  var title = ""
  var artist = ""
}

/// What the home-screen widgets show. The app writes it and the widget
/// extension reads it, through a folder that both share (App Group).
struct WidgetSnapshot: Codable, Equatable {
  var id = ""
  var title = ""
  var artist = ""
  var playing = false
  var duration: TimeInterval = 0
  var updatedAt = Date(timeIntervalSince1970: 0)
  /// The playlist or album being played; may be empty.
  var context = ""
  /// The next few tracks; empty while another device plays.
  var queue = [WidgetQueueItem]()
  /// The language chosen in the app; empty follows the system.
  var language = ""

  var hasTrack: Bool { !title.isEmpty }

  /// The app was closed while playing if it hasn't been heard of for longer
  /// than the track takes.
  var playingUntil: Date { updatedAt.addingTimeInterval(max(duration, 60) + 60) }

  func shown(at date: Date) -> WidgetSnapshot {
    var copy = self
    if date >= playingUntil { copy.playing = false }
    return copy
  }

  /// Takes over the playback state that Dart sends (`WidgetBridge.update`).
  mutating func apply(playback args: [String: Any], at date: Date = Date()) {
    let next = args["id"] as? String ?? ""
    // On to the next track: it leaves the list right away, before Dart sends
    // the new one
    if next != id, let first = queue.first, first.id == next { queue.removeFirst() }
    id = next
    title = args["title"] as? String ?? ""
    artist = args["artist"] as? String ?? ""
    playing = args["isPlaying"] as? Bool == true || args["isBuffering"] as? Bool == true
    duration = ((args["durationMs"] as? NSNumber)?.doubleValue ?? 0) / 1000
    updatedAt = date
  }

  /// Takes over the source and the next tracks (`WidgetBridge.updateQueue`).
  mutating func apply(queue args: [String: Any]) {
    context = args["context"] as? String ?? ""
    queue = (args["items"] as? [[String: Any]] ?? []).map {
      WidgetQueueItem(
        id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "",
        artist: $0["artist"] as? String ?? "")
    }
  }

  /// Nothing is played any more; only the language stays.
  mutating func clear() {
    let language = language
    self = WidgetSnapshot()
    self.language = language
  }
}

extension WidgetSnapshot {
  /// Fields can be missing: the file may come from an older version of the app.
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T {
      try values.decodeIfPresent(T.self, forKey: key) ?? fallback
    }
    self.init()
    id = try value(.id, id)
    title = try value(.title, title)
    artist = try value(.artist, artist)
    playing = try value(.playing, playing)
    duration = try value(.duration, duration)
    updatedAt = try value(.updatedAt, updatedAt)
    context = try value(.context, context)
    queue = try value(.queue, queue)
    language = try value(.language, language)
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

import Foundation

/// A line of the lyrics, from the moment it is sung to the next one.
///
/// Written as a short list instead of with names, because a Live Activity takes
/// no more than 4 KB.
struct LyricsLine: Hashable {
  /// Milliseconds into the song.
  var at: Int
  /// Empty while nothing is sung.
  var text = ""
  var translation = ""
  /// Parts of `text` that fit the Dynamic Island.
  var pieces = [Piece]()

  struct Piece: Hashable {
    var at: Int
    /// Characters of `text`.
    var from: Int
    var count: Int
  }

  func words(_ piece: Piece) -> String {
    String(text.dropFirst(piece.from).prefix(piece.count))
  }

  /// Takes over pieces that come as plain text, in order.
  mutating func setPieces(_ parts: [(at: Int, text: String)]) {
    var rest = text[...]
    pieces = parts.compactMap { part in
      guard let range = rest.range(of: part.text) else { return nil }
      rest = rest[range.upperBound...]
      return Piece(
        at: part.at, from: text.distance(from: text.startIndex, to: range.lowerBound),
        count: part.text.count)
    }
  }
}

extension LyricsLine: Codable {
  init(from decoder: Decoder) throws {
    var list = try decoder.unkeyedContainer()
    at = try list.decode(Int.self)
    text = try list.decode(String.self)
    translation = try list.decode(String.self)
    let numbers = try list.decode([Int].self)
    pieces = stride(from: 0, to: numbers.count - 2, by: 3).map {
      Piece(at: at + numbers[$0], from: numbers[$0 + 1], count: numbers[$0 + 2])
    }
  }

  func encode(to encoder: Encoder) throws {
    var list = encoder.unkeyedContainer()
    try list.encode(at)
    try list.encode(text)
    try list.encode(translation)
    try list.encode(pieces.flatMap { [$0.at - at, $0.from, $0.count] })
  }
}

/// The song that live lyrics belong to, with all of its lines.
struct LyricsSong {
  var title = ""
  var artist = ""
  var playing = false
  /// When the song began, had it been playing ever since.
  var startedAt = Date(timeIntervalSince1970: 0)
  var duration: TimeInterval = 0
  var lines = [LyricsLine]()

  var endsAt: Date { startedAt.addingTimeInterval(max(1, duration)) }

  /// What Dart sends (`MethodChannelLyricBridge.setLiveLyrics`).
  init(_ args: [String: Any], now: Date = Date()) {
    func seconds(_ key: String) -> TimeInterval {
      ((args[key] as? NSNumber)?.doubleValue ?? 0) / 1000
    }
    title = args["title"] as? String ?? ""
    artist = args["artist"] as? String ?? ""
    playing = args["playing"] as? Bool ?? false
    startedAt = now.addingTimeInterval(-seconds("positionMs"))
    duration = seconds("durationMs")
    lines = (args["lines"] as? [[String: Any]] ?? []).map {
      var line = LyricsLine(
        at: ($0["at"] as? NSNumber)?.intValue ?? 0, text: $0["text"] as? String ?? "",
        translation: $0["translation"] as? String ?? "")
      line.setPieces(
        ($0["chunks"] as? [[Any]] ?? []).compactMap {
          guard let at = $0.first as? NSNumber, let text = $0.last as? String else { return nil }
          return (at.intValue, text)
        })
      return line
    }
  }

  func position(at date: Date) -> Int { Int(date.timeIntervalSince(startedAt) * 1000) }

  /// The line being sung; nil before the first one.
  func current(at date: Date) -> Int? {
    let now = position(at: date)
    return lines.lastIndex { $0.at <= now }
  }

  /// As many lines from the current one on as fit into `bytes`, and the index
  /// of the first one left out.
  func window(at date: Date, bytes: Int) -> (lines: [LyricsLine], next: Int) {
    let now = position(at: date)
    let current = current(at: date)
    if !playing {
      // Nothing moves, so only what is sung right now counts
      guard let current else { return ([], lines.count) }
      var line = lines[current]
      line.pieces = line.pieces.last { $0.at <= now }.map { [$0] } ?? []
      return ([line], lines.count)
    }
    // The song shows until the first line
    var cut = current == nil && !lines.isEmpty ? [LyricsLine(at: 0)] : []
    var left = bytes
    let encoder = JSONEncoder()
    for index in (current ?? 0)..<max(lines.count, current ?? 0) {
      left -= ((try? encoder.encode(lines[index]).count) ?? bytes) + 1
      if left < 0 || cut.count == LyricsSong.most { return (cut, index) }
      cut.append(lines[index])
    }
    return (cut, lines.count)
  }

  /// Each line is a view that the system draws and keeps.
  static let most = 30
}

#if canImport(ActivityKit) && os(iOS)
  import ActivityKit

  /// Live lyrics on the lock screen and in the Dynamic Island: what the app
  /// sends to the view in the widget extension.
  struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
      var title: String
      var artist: String
      var playing: Bool
      /// When the track started and will end, so that the bar and the lines move
      /// on their own.
      var startedAt: Date
      var endsAt: Date
      /// From the line being sung on; empty without lyrics.
      var lines: [LyricsLine]
      /// How the lock screen card looks.
      var transparent: Bool
      var progress: Bool
    }
  }
#endif

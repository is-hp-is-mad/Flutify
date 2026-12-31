import CoreGraphics
import Foundation

// Checks what the iOS widgets are told and the colors they take from a cover.
// Runs on a Mac, without a simulator:
//
// swiftc -parse-as-library ios/Shared/WidgetStore.swift \
//   ios/Widgets/CoverArt.swift tool/test_ios_widgets.swift \
//   -target "$(uname -m)-apple-macos14.0" -o /tmp/flutify-ios-widgets-test

private func check(_ condition: Bool, _ message: String) {
  if !condition {
    FileHandle.standardError.write(Data("FAILED: \(message)\n".utf8))
    exit(1)
  }
}

private func playback(_ id: String, playing: Bool = true, buffering: Bool = false) -> [String: Any] {
  [
    "id": id, "title": "Song \(id)", "artist": "Artist", "durationMs": NSNumber(value: 200_000),
    "isPlaying": playing, "isBuffering": buffering,
  ]
}

private func queue(_ ids: String...) -> [String: Any] {
  ["context": "Mix", "items": ids.map { ["id": $0, "title": "Song \($0)", "artist": "Artist"] }]
}

private func testSnapshot() throws {
  let start = Date(timeIntervalSince1970: 1_000_000)
  var state = WidgetSnapshot()
  state.language = "ja"
  state.apply(queue: queue("a", "b", "c"))
  state.apply(playback: playback("a"), at: start)
  check(state.title == "Song a" && state.playing && state.duration == 200, "playback is taken over")
  check(state.queue.map(\.id) == ["b", "c"], "the track that starts leaves the list")
  state.apply(playback: playback("a", playing: false), at: start)
  check(state.queue.map(\.id) == ["b", "c"] && !state.playing, "a pause leaves the list alone")
  state.apply(playback: playback("x", playing: false, buffering: true), at: start)
  check(state.queue.map(\.id) == ["b", "c"] && state.playing, "a track from elsewhere, loading")
  check(state.shown(at: start.addingTimeInterval(200)).playing, "still playing within the track")
  check(!state.shown(at: start.addingTimeInterval(300)).playing, "the app is gone after that")

  let stored = try JSONDecoder().decode(
    WidgetSnapshot.self, from: JSONEncoder().encode(state))
  check(stored == state, "stored and read back")
  let old = #"{"title":"T","artist":"A","playing":true,"duration":5,"updatedAt":10}"#
  let read = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(old.utf8))
  check(read.title == "T" && read.playing && read.queue.isEmpty, "file of an older version")

  state.clear()
  check(!state.hasTrack && state.queue.isEmpty && state.context.isEmpty, "cleared")
  check(state.language == "ja", "the language stays")
}

private func pixels(_ parts: (UInt8, UInt8, UInt8, Int)...) -> [UInt8] {
  parts.flatMap { r, g, b, count in Array(repeating: [r, g, b, 255], count: count).flatMap { $0 } }
}

/// Contrast of white text on a color (WCAG).
private func contrast(_ color: CoverColor) -> Double {
  func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
  let light =
    0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
  return 1.05 / (light + 0.05)
}

private func testColor() {
  let red = CoverColor.main(of: pixels((240, 240, 240, 800), (200, 40, 40, 200)))
  check(red.red > red.green * 1.5 && red.red > red.blue * 1.5, "a vivid part wins over white")
  let gray = CoverColor.main(of: pixels((128, 128, 128, 998), (0, 255, 0, 2)))
  check(abs(gray.red - gray.green) < 0.01, "specks don't count")
  let round = CoverColor(red: 0.2, green: 0.5, blue: 0.7)
  let (h, s, l) = round.hsl
  let back = CoverColor(hue: h, saturation: s, lightness: l)
  check(
    abs(back.red - 0.2) < 0.001 && abs(back.green - 0.5) < 0.001 && abs(back.blue - 0.7) < 0.001,
    "to hue, saturation and lightness and back")
  for r in stride(from: 0, through: 255, by: 51) {
    for g in stride(from: 0, through: 255, by: 51) {
      for b in stride(from: 0, through: 255, by: 51) {
        let color = CoverColor.main(of: pixels((UInt8(r), UInt8(g), UInt8(b), 100)))
        check(contrast(color) >= 4.5, "white text is readable on \(r),\(g),\(b): \(contrast(color))")
      }
    }
  }
  check(CoverColor.main(of: []).hsl.2 <= 0.26, "no pixels")
}

private func testCover() {
  guard let cover = CoverArt.sampleCover, let art = CoverArt(cover) else {
    check(false, "no picture")
    return
  }
  check(art.backdrop.width == 64 && art.backdrop.height == 64, "the backdrop is small")
  check(art.faded.width == cover.width, "the cover keeps its size")
  // A wide picture is cut to a square
  let wide = cover.cropping(to: CGRect(x: 0, y: 0, width: 300, height: 100))!
  check(CoverArt(wide).map { $0.faded.width == 100 && $0.faded.height == 100 } ?? false, "square")
}

@main
enum IosWidgetsTest {
  static func main() throws {
    try testSnapshot()
    testColor()
    testCover()
    print("iOS widgets: OK")
  }
}

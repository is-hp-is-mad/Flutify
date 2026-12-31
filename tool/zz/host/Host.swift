// TEMPORARY: stands in for the app. Writes the state named in the launch arguments, and answers the widgets' buttons like the app does.
import SwiftUI
import UIKit
import WidgetKit

enum Fake {
  static var log: URL { WidgetStore.folder!.appendingPathComponent("zz.log") }
  static func note(_ s: String) {
    let old = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
    try? (old + s + "\n").write(to: log, atomically: true, encoding: .utf8)
  }
  static let songs = [("Blinding Lights", "The Weeknd"), ("晴天", "周杰伦"), ("A Very Long Song Title That Does Not Fit Into One Line of the Widget", "Somebody With a Long Name, Somebody Else"), ("夜に駆ける", "YOASOBI"), ("As It Was", "Harry Styles"), ("Levitating", "Dua Lipa")]
  static func queue(_ from: Int) -> [String: Any] {
    ["context": "深夜驾驶", "items": (from..<songs.count).map { ["id": "q\($0)", "title": songs[$0].0, "artist": songs[$0].1] }]
  }
  static func cover(_ kind: String) {
    let r = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 640), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
    let image = r.image { c in
      func fill(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat, _ rect: CGRect, round: Bool = false) {
        UIColor(hue: h, saturation: s, brightness: b, alpha: 1).setFill()
        round ? UIBezierPath(ovalIn: rect).fill() : UIBezierPath(rect: rect).fill()
      }
      if kind == "white" {
        fill(0, 0, 0.97, CGRect(x: 0, y: 0, width: 640, height: 640)); fill(0.08, 0.7, 0.95, CGRect(x: 200, y: 160, width: 240, height: 240), round: true)
        fill(0, 0, 0.1, CGRect(x: 60, y: 520, width: 520, height: 30))
      } else {
        for i in 0..<16 { fill(0.55 + CGFloat(i) * 0.012, 0.75, 0.95 - CGFloat(i) * 0.03, CGRect(x: 0, y: i * 40, width: 640, height: 40)) }
        fill(0.03, 0.8, 0.95, CGRect(x: 330, y: 90, width: 220, height: 220), round: true)
        for i in 0..<9 { fill(0.7, 0.6, 0.2, CGRect(x: i * 72, y: 640 - 120 - (i * 53) % 130, width: 60, height: 260)) }
      }
    }
    try! image.jpegData(compressionQuality: 0.9)!.write(to: WidgetStore.coverFile!)
  }
  static func write(_ mode: String) {
    var s = WidgetSnapshot()
    if ProcessInfo.processInfo.arguments.contains("en") { s.language = "en" } else if ProcessInfo.processInfo.arguments.contains("ja") { s.language = "ja" } else { s.language = "zh-CN" }
    if mode != "idle" {
      cover(mode == "white" ? "white" : "blue")
      s.apply(playback: ["id": "now", "title": mode == "white" ? "很长很长很长的歌名，一行放不下，要换到第二行才能放完" : "稻香", "artist": "周杰伦", "durationMs": NSNumber(value: 3_600_000), "isPlaying": mode != "paused"])
      s.apply(queue: mode == "short" ? ["context": "", "items": [[String: Any]]()] : queue(0))
    }
    WidgetStore.save(s); note("state \(mode)"); WidgetCenter.shared.reloadAllTimelines()
  }
  static func change(_ f: (inout WidgetSnapshot) -> Void) { var s = WidgetStore.load(); f(&s); WidgetStore.save(s); WidgetCenter.shared.reloadAllTimelines() }
}

@main struct Host: App {
  init() {
    IntentCommands.run = { name, opens in
      Fake.note("run \(name) opens=\(opens) front=\(UIApplication.shared.applicationState == .active)")
      Fake.change { if name == "toggle" { $0.playing.toggle() }; if name == "resume" { $0.playing = true; $0.updatedAt = Date() } }
    }
    IntentCommands.playQueueItem = { index, id, opens in
      Fake.note("item \(index) \(id) opens=\(opens) front=\(UIApplication.shared.applicationState == .active)")
      Fake.change { let q = $0.queue[index]; $0.apply(playback: ["id": q.id, "title": q.title, "artist": q.artist, "durationMs": NSNumber(value: 3_600_000), "isPlaying": true]); $0.queue.removeFirst(min($0.queue.count, index + 1)) }
    }
    if let m = ProcessInfo.processInfo.arguments.first(where: { ["playing", "paused", "idle", "white", "short"].contains($0) }) { Fake.write(m) }
  }
  var body: some Scene { WindowGroup { Text("host") } }
}

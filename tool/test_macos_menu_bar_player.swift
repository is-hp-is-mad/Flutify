import Cocoa
import SwiftUI

// Checks the Dock menu and draws the menu bar player into PNG files, light and
// dark, without the app or a visible window. Compile with:
//
// swiftc -parse-as-library -target "$(uname -m)-apple-macos12.0" \
//   macos/Runner/NowPlayingModel.swift macos/Runner/DockMenu.swift \
//   macos/Runner/MenuBarPlayer.swift tool/test_macos_menu_bar_player.swift \
//   -o /tmp/flutify-menu-bar-player-test
//
// Usage: flutify-menu-bar-player-test <output directory>

private func check(_ condition: Bool, _ message: String) {
  if !condition {
    FileHandle.standardError.write("FAILED: \(message)\n".data(using: .utf8)!)
    exit(1)
  }
}

private func pump(_ seconds: TimeInterval) {
  RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
}

private func cover() -> NSImage {
  NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
    NSGradient(starting: .systemPurple, ending: .systemOrange)!.draw(in: rect, angle: 60)
    return true
  }
}

/// Draws [view] as it looks in a popover with [appearance].
private func draw(_ view: MenuBarPlayerView, _ appearance: NSAppearance.Name, to path: String) {
  let hosting = NSHostingView(rootView: view)
  hosting.appearance = NSAppearance(named: appearance)
  hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
  let window = NSWindow(
    contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.appearance = hosting.appearance
  window.backgroundColor = .windowBackgroundColor
  window.contentView = hosting
  hosting.layoutSubtreeIfNeeded()
  pump(0.3)
  let size = hosting.bounds.size
  check(size.width == MenuBarPlayerView.width, "width is \(size.width)")
  let scale: CGFloat = 2
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  bitmap.size = size
  hosting.appearance!.performAsCurrentDrawingAppearance {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor.windowBackgroundColor.setFill()
    hosting.bounds.fill()
    NSGraphicsContext.restoreGraphicsState()
  }
  hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
  try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
  print("\(path): \(Int(size.width))x\(Int(size.height))")
}

private func testDockMenu() {
  let menu = DockMenu()
  let model = NowPlayingModel()
  check(menu.build(from: model) == nil, "turned off: no menu")
  menu.update([
    "recentTitle": "最近播放",
    "commands": [
      ["uri": "flutify:toggle", "label": "播放/暂停"], ["uri": "flutify:next", "label": "下一首"],
      ["uri": "flutify:previous", "label": "上一首"],
    ],
    "recents": [["uri": "spotify:playlist:1", "label": "歌单"], ["uri": 3]],
  ])
  var items = menu.build(from: model)!.items
  check(items.count == 6, "3 commands, separator, title, 1 valid entry; got \(items.count)")
  check(!items[0].isEnabled, "nothing to play yet")
  check(!items[4].isEnabled && items[5].isEnabled, "only the entry can be chosen")

  model.setTrack(title: String(repeating: "长", count: 80), artist: "歌手", duration: 100)
  model.setPlayback(playing: true, buffering: false, position: 5, canNext: false, canPrevious: true)
  items = menu.build(from: model)!.items
  check(items[0].title.count == 60 && !items[0].isEnabled, "song on top, shortened")
  check(items[1].isEnabled && !items[2].isEnabled && items[3].isEnabled, "no next song")

  var opened: String?
  menu.onOpenLink = { opened = $0 }
  let recent = items.last!
  NSApp.sendAction(recent.action!, to: recent.target, from: recent)
  check(opened == "spotify:playlist:1", "recent entry opens its link")
}

private func testPosition() {
  let model = NowPlayingModel()
  model.setTrack(title: "a", artist: "", duration: 10)
  model.setPlayback(playing: true, buffering: false, position: 9.9, canNext: true, canPrevious: true)
  pump(0.3)
  check(model.currentPosition == 10, "stops at the end")
  model.setPlayback(playing: false, buffering: false, position: 3, canNext: true, canPrevious: true)
  pump(0.1)
  check(model.currentPosition == 3, "stands still while paused")
  var sought: TimeInterval?
  model.onSeek = { sought = $0 }
  model.seek(to: 7)
  check(sought == 7 && model.currentPosition == 7, "seek shows right away")
  check(MenuBarPlayerView.clock(3725) == "1:02:05", "clock with hours")
  check(MenuBarPlayerView.clock(65) == "1:05", "clock")
}

@main
enum Main {
  static func main() {
    _ = NSApplication.shared
    testDockMenu()
    testPosition()
    let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()
    let labels = MenuBarPlayer.Labels(
      play: "播放", pause: "暂停", next: "下一首", previous: "上一首", open: "打开 Flutify",
      idle: "还没有播放歌曲")
    let idle = NowPlayingModel()
    let playing = NowPlayingModel()
    playing.setTrack(
      title: "一首名字特别特别长的歌，长到一行放不下需要省略", artist: "歌手甲、歌手乙", duration: 245)
    playing.setArtwork(cover())
    playing.setPlayback(
      playing: true, buffering: false, position: 83, canNext: true, canPrevious: true)
    let paused = NowPlayingModel()
    paused.setTrack(title: "Song", artist: "Artist", duration: 3725)
    paused.setPlayback(
      playing: false, buffering: false, position: 0, canNext: false, canPrevious: true)
    for (mode, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      for (state, model) in [("idle", idle), ("playing", playing), ("paused", paused)] {
        draw(
          MenuBarPlayerView(model: model, labels: labels, openWindow: {}), name,
          to: "\(out)/\(state)-\(mode).png")
      }
    }
    let icon = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 17, pixelsHigh: 16, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: icon)
    MenuBarPlayer.icon.draw(in: NSRect(x: 0, y: 0, width: 17, height: 16))
    try! icon.representation(using: .png, properties: [:])!
      .write(to: URL(fileURLWithPath: "\(out)/icon-1x.png"))
    print("menu bar player: all checks passed")
  }
}

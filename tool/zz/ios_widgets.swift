// TEMPORARY: draws the widget views into pictures.
import AppKit
import SwiftUI
import WidgetKit
@main struct Main {
  @MainActor static func main() {
    _ = NSApplication.shared
    let s = 170.0
    let ctx = CGContext(data: nil, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0.8, green: 0.35, blue: 0.3, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
    ctx.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.6, alpha: 1)); ctx.fillEllipse(in: CGRect(x: 60, y: 60, width: 180, height: 180))
    let cover = ctx.makeImage()!
    var snap = WidgetSnapshot(); snap.title = "晴天 - 一首名字特别特别长的歌"; snap.artist = "周杰伦"; snap.playing = true; snap.duration = 200; snap.updatedAt = Date()
    var paused = snap; paused.playing = false; paused.title = "晴天"
    let entries = [("playing", NowPlayingEntry(date: Date(), snapshot: snap, cover: cover)), ("paused", NowPlayingEntry(date: Date(), snapshot: paused, cover: cover)), ("idle", NowPlayingEntry.empty)]
    for scheme in [ColorScheme.light, .dark] {
      let view = HStack(alignment: .top, spacing: 14) {
        ForEach(entries, id: \.0) { e in
          VStack(spacing: 14) {
            SmallPlayer(entry: e.1).padding(16).frame(width: s, height: s).background(scheme == .dark ? Color.black : .white).clipShape(RoundedRectangle(cornerRadius: 24))
            MediumPlayer(entry: e.1).padding(16).frame(width: 364, height: s).background(scheme == .dark ? Color.black : .white).clipShape(RoundedRectangle(cornerRadius: 24))
            LockScreenPlayer(entry: e.1).frame(width: 172, height: 76)
          }
        }
      }.padding(16).background(Color.gray).environment(\.colorScheme, scheme)
      let host = NSHostingView(rootView: view)
      host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
      host.frame = CGRect(origin: .zero, size: host.fittingSize)
      let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.contentView = host
      RunLoop.main.run(until: Date().addingTimeInterval(1))
      let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width) * 2, pixelsHigh: Int(host.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
      rep.size = host.bounds.size
      host.cacheDisplay(in: host.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "out/widgets-\(scheme == .dark ? "dark" : "light").png"))
    }
  }
}

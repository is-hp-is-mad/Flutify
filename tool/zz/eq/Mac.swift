import AppKit
@main struct M { static func main() { let a = NSApplication.shared; a.setActivationPolicy(.accessory)
  let w = NSWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
  DispatchQueue.main.async { Probe.shared.start { exit(0) }; w.contentView = Probe.shared.web; w.orderFrontRegardless() }; a.run() } }

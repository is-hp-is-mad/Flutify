import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override init() {
    super.init()
    // spotify: links (CFBundleURLTypes in Info.plist). Received via Apple
    // Event, so it does not depend on whether FlutterAppDelegate implements
    // application(_:open:); on cold start the link also arrives before the
    // window
    NSAppleEventManager.shared().setEventHandler(
      self,
      andSelector: #selector(handleGetURL(_:withReplyEvent:)),
      forEventClass: AEEventClass(kInternetEventClass),
      andEventID: AEEventID(kAEGetURL))
  }

  @objc private func handleGetURL(
    _ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor
  ) {
    guard let link = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else {
      return
    }
    NSApp.windows.first(where: { $0 is MainFlutterWindow })?.makeKeyAndOrderFront(self)
    NSApp.activate(ignoringOtherApps: true)
    SpotifyLinks.shared.deliver(link)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // Closing the last window does not quit: ⌘W / the red close button only
    // hides the main window (music keeps playing), the app and Dock icon
    // stay, and clicking the Dock icon restores the window via
    // applicationShouldHandleReopen.
    // Actually quitting goes through ⌘Q / the `退出 Flutify` menu item.
    return false
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
    -> Bool
  {
    // macOS convention: the red traffic light only hides the window (music
    // keeps playing in the background); clicking the Dock icon restores the
    // main window
    let main = sender.windows.first(where: { $0 is MainFlutterWindow })
    // Super lyrics on another display also count as a visible window.
    let hidden = main.map { !$0.isVisible && !$0.isMiniaturized } ?? false
    if !flag || hidden {
      main?.makeKeyAndOrderFront(self)
    }
    return true
  }

  override func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    DockMenu.shared.build()
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

/// spotify: links opened in the system (channel `flutify/protocol`, same Dart
/// logic as Windows / Android).
/// Ready only once the Dart side has read initialLink; links that arrive
/// before then are held.
final class SpotifyLinks {
  static let shared = SpotifyLinks()

  private var channel: FlutterMethodChannel?
  private var pending: String?
  private var dartReady = false

  func attach(messenger: FlutterBinaryMessenger) {
    dartReady = false
    let channel = FlutterMethodChannel(name: "flutify/protocol", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      if call.method == "initialLink" {
        result(self.pending ?? "")
        self.pending = nil
        self.dartReady = true
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  func deliver(_ link: String) {
    guard dartReady, let channel = channel else {
      pending = link
      return
    }
    channel.invokeMethod("openLink", arguments: link)
  }
}

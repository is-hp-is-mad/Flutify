import Cocoa
import FlutterMacOS

/// Super lyrics on other displays (channel `flutify/super_screen`).
///
/// Each display the user turns on gets a borderless window with a Flutter
/// engine of its own, running the same program with an argument that makes it
/// draw only the lyrics. That engine has none of the app's plugins; the
/// messages from the app are passed on without looking into them.
final class SuperScreenChannel {
  private static var shared: SuperScreenChannel?

  static func register(messenger: FlutterBinaryMessenger, mainWindow: NSWindow) {
    shared = SuperScreenChannel(messenger: messenger, mainWindow: mainWindow)
  }

  private let channel: FlutterMethodChannel
  private weak var mainWindow: NSWindow?
  private var mirrors: [String: SuperScreenWindow] = [:]
  private var screenObserver: NSObjectProtocol?
  private var sleepObservers: [NSObjectProtocol] = []

  private init(messenger: FlutterBinaryMessenger, mainWindow: NSWindow) {
    channel = FlutterMethodChannel(name: "flutify/super_screen", binaryMessenger: messenger)
    self.mainWindow = mainWindow
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "displays":
        result(self.displays())
      case "open":
        result(self.open(call.arguments as? String ?? ""))
      case "close":
        self.close(call.arguments as? String ?? "")
        result(nil)
      case "send":
        if let arguments = call.arguments as? [String: Any],
          let id = arguments["id"] as? String
        {
          self.mirrors[id]?.send(arguments["message"])
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    screenObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.screensChanged()
    }
    // Sleeping displays can be reported as unplugged.
    for (name, method) in [
      (NSWorkspace.screensDidSleepNotification, "sleep"),
      (NSWorkspace.screensDidWakeNotification, "wake"),
    ] {
      sleepObservers.append(
        NSWorkspace.shared.notificationCenter.addObserver(
          forName: name, object: nil, queue: .main
        ) { [weak self] _ in
          self?.channel.invokeMethod(method, arguments: nil)
        })
    }
  }

  /// The same for one display across restarts, unlike its number.
  private static func id(of screen: NSScreen) -> String {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    guard let number = screen.deviceDescription[key] as? NSNumber else {
      return screen.localizedName
    }
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
      let text = CFUUIDCreateString(nil, uuid)
    else {
      return "display-\(number)"
    }
    return text as String
  }

  private func displays() -> [[String: Any]] {
    NSScreen.screens.map { screen in
      let size = screen.convertRectToBacking(screen.frame).size
      return [
        "id": Self.id(of: screen),
        "name": screen.localizedName,
        "width": Int(size.width),
        "height": Int(size.height),
        "current": screen == mainWindow?.screen,
      ]
    }
  }

  private func open(_ id: String) -> Bool {
    if mirrors[id] != nil { return true }
    guard let screen = NSScreen.screens.first(where: { Self.id(of: $0) == id }) else {
      return false
    }
    mirrors[id] = SuperScreenWindow(screen: screen) { [weak self] method, argument in
      self?.channel.invokeMethod(method, arguments: method == "command" ? argument : id)
    }
    return true
  }

  private func close(_ id: String) {
    mirrors.removeValue(forKey: id)?.tearDown()
  }

  private func screensChanged() {
    for (id, window) in mirrors {
      if let screen = NSScreen.screens.first(where: { Self.id(of: $0) == id }) {
        // Another resolution or arrangement.
        window.setFrame(screen.frame, display: true)
      } else {
        close(id)
        channel.invokeMethod("closed", arguments: id)
      }
    }
    channel.invokeMethod("displaysChanged", arguments: nil)
  }
}

/// A borderless window that fills one display, above the menu bar and Dock.
private final class SuperScreenWindow: NSWindow {
  private let controller: FlutterViewController
  private let mirrorChannel: FlutterMethodChannel

  init(screen: NSScreen, onCall: @escaping (String, Any?) -> Void) {
    let project = FlutterDartProject()
    project.dartEntrypointArguments = ["--super-screen-mirror"]
    controller = FlutterViewController(project: project)
    mirrorChannel = FlutterMethodChannel(
      name: "flutify/super_screen_mirror", binaryMessenger: controller.engine.binaryMessenger)
    super.init(
      contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    mirrorChannel.setMethodCallHandler { call, result in
      onCall(call.method, call.arguments)
      result(nil)
    }
    title = "Flutify"
    backgroundColor = .black
    isReleasedWhenClosed = false
    isExcludedFromWindowsMenu = true
    level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
    collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    contentViewController = controller
    setFrame(screen.frame, display: true)
    // The main window keeps the keyboard until this one is clicked.
    orderFrontRegardless()
  }

  // Borderless windows refuse the keyboard by default.
  override var canBecomeKey: Bool { true }

  // Don't let AppKit move it below the menu bar.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }

  func send(_ message: Any?) {
    mirrorChannel.invokeMethod("message", arguments: message)
  }

  func tearDown() {
    mirrorChannel.setMethodCallHandler(nil)
    orderOut(nil)
    contentViewController = nil
    controller.engine.shutDownEngine()
    close()
  }
}

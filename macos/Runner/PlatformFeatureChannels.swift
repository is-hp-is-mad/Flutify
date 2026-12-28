import Cocoa
import FlutterMacOS

/// Connects the Dock menu (`flutify/icon_menu`) and the menu bar player
/// (`flutify/menu_bar_player`) to Dart; see lib/services/platform_features.
enum PlatformFeatureChannels {
  static func register(messenger: FlutterBinaryMessenger, mainWindow: NSWindow) {
    let showWindow = { [weak mainWindow] in
      NSApp.activate(ignoringOtherApps: true)
      mainWindow?.deminiaturize(nil)
      mainWindow?.makeKeyAndOrderFront(nil)
    }

    DockMenu.shared.onOpenLink = { link in
      showWindow()
      SpotifyLinks.shared.deliver(link)
    }
    FlutterMethodChannel(name: "flutify/icon_menu", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "update", let arguments = call.arguments as? [String: Any] else {
          result(FlutterMethodNotImplemented)
          return
        }
        DockMenu.shared.update(arguments)
        result(nil)
      }

    MenuBarPlayer.shared.onOpenWindow = showWindow
    FlutterMethodChannel(name: "flutify/menu_bar_player", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "configure", let arguments = call.arguments as? [String: Any] else {
          result(FlutterMethodNotImplemented)
          return
        }
        func text(_ key: String) -> String { arguments[key] as? String ?? "" }
        MenuBarPlayer.shared.configure(
          enabled: arguments["enabled"] as? Bool ?? false,
          labels: .init(
            play: text("play"), pause: text("pause"), next: text("next"),
            previous: text("previous"), open: text("open"), idle: text("idle")))
        result(nil)
      }
  }
}

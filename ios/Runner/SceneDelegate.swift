import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  // Opened from the icon's menu or a widget
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if let item = connectionOptions.shortcutItem { PlatformFeatures.shared.open(item) }
    PlatformFeatures.shared.open(connectionOptions.urlContexts)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    PlatformFeatures.shared.open(URLContexts)
  }

  override func windowScene(
    _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    PlatformFeatures.shared.open(shortcutItem)
    completionHandler(true)
  }
}

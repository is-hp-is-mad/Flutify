import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var motionVideo: MotionVideoChannel?
  private var transitionTask: UIBackgroundTaskIdentifier = .invalid
  private var transitionRevision = 0

  // Keep the local playlist server alive while one track gives way to
  // the next. Release on actual progress, cancellation, or expiration.
  private func setPlaybackTransition(_ active: Bool) {
    transitionRevision += 1
    if transitionTask != .invalid {
      UIApplication.shared.endBackgroundTask(transitionTask)
      transitionTask = .invalid
    }
    guard active else { return }
    let revision = transitionRevision
    let finish = { [weak self] in
      guard let self, self.transitionRevision == revision else { return }
      self.setPlaybackTransition(false)
    }
    transitionTask = UIApplication.shared.beginBackgroundTask(
      withName: "Flutify track transition", expirationHandler: finish
    )
    DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: finish)
    do {
      try AVAudioSession.sharedInstance().setActive(true)
    } catch {
      NSLog("[audio] Could not activate playback (%ld)", (error as NSError).code)
    }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Configure music playback without taking audio focus until playback starts.
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    } catch {
      NSLog("[audio] Could not set the playback category (%ld)", (error as NSError).code)
    }
    PlatformFeatures.shared.takeIntents()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    if let registrar = registry.registrar(forPlugin: "FlutifyPlaybackTransition") {
      let channel = FlutterMethodChannel(
        name: "com.flutify/playback_transition", binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "setActive", let active = call.arguments as? Bool else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.setPlaybackTransition(active)
        result(nil)
      }
    }
    if let registrar = registry.registrar(forPlugin: "FlutifyPlatformFeatures") {
      PlatformFeatures.shared.register(messenger: registrar.messenger())
    }
    if let registrar = registry.registrar(forPlugin: "MotionVideoPlugin") {
      motionVideo = MotionVideoChannel(registrar: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "FlutifyNativeGlass") {
      registrar.register(
        NativeGlassFactory(messenger: registrar.messenger()),
        withId: "com.flutify/native_glass"
      )
    }
  }
}

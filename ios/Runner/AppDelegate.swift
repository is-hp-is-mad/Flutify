import AVFoundation
import Flutter
import UIKit

/// Whether a song that the system stopped may play on by itself.
///
/// WebKit plays in a process of its own and only reports that it was paused,
/// not why. Flutify plays on only if the song stopped because the app went to
/// the background, never over another app and never through the speaker after
/// headphones were unplugged. Calls, Siri and alarms outrank an app, so the
/// system turns the request down by itself.
final class PlaybackInterruption {
  private static let recent: TimeInterval = 5
  private var leftForeground = Date.distantPast
  private var lostOutput = Date.distantPast
  private var observers: [NSObjectProtocol] = []

  init() {
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.leftForeground = Date() },
      center.addObserver(
        forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
      ) { [weak self] note in
        let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
          .flatMap(AVAudioSession.RouteChangeReason.init)
        if reason == .oldDeviceUnavailable { self?.lostOutput = Date() }
      },
    ]
  }

  deinit { observers.forEach(NotificationCenter.default.removeObserver) }

  /// The answer, and what it rests on for the diagnostic log.
  func check() -> [String: Any] {
    let session = AVAudioSession.sharedInstance()
    let left = Date().timeIntervalSince(leftForeground) < Self.recent
    let lost = Date().timeIntervalSince(lostOutput) < Self.recent
    let other = session.isOtherAudioPlaying || session.secondaryAudioShouldBeSilencedHint
    return [
      "mayPlayOn": left && !lost && !other,
      "leftForeground": left, "lostOutput": lost, "otherAudio": other,
    ]
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var motionVideo: MotionVideoChannel?
  private var transitionTask: UIBackgroundTaskIdentifier = .invalid
  private var transitionRevision = 0
  private let interruption = PlaybackInterruption()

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
    // In the foreground the song that is still playing in WebKit's process has
    // an audio session of its own, which this one could interrupt.
    guard UIApplication.shared.applicationState == .background else { return }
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
        if call.method == "interruption" {
          result(self?.interruption.check() ?? [:])
          return
        }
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

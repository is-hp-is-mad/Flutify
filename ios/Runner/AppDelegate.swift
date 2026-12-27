import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var motionVideo: MotionVideoChannel?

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
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    if let registrar = registry.registrar(forPlugin: "MotionVideoPlugin") {
      motionVideo = MotionVideoChannel(registrar: registrar)
    }
    registry.registrar(forPlugin: "FlutifyNativeGlass")?.register(
      NativeGlassFactory(), withId: "com.flutify/native_glass"
    )
  }
}

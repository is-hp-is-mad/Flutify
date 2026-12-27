import Flutter
import UIKit

/// Only the material is native. Flutter owns gestures, labels and accessibility.
final class NativeGlassFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    let options = args as? [String: Any]
    return NativeGlassView(
      frame: frame,
      radius: CGFloat(options?["radius"] as? Double ?? 0),
      dark: options?["dark"] as? Bool ?? false
    )
  }
}

private final class NativeGlassView: NSObject, FlutterPlatformView {
  private let surface: UIVisualEffectView

  init(frame: CGRect, radius: CGFloat, dark: Bool) {
    if #available(iOS 26.0, *) {
      surface = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
      surface.cornerConfiguration = .capsule(maximumRadius: radius)
    } else {
      surface = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
      surface.layer.cornerCurve = .continuous
      surface.layer.cornerRadius = radius
      surface.clipsToBounds = true
    }
    surface.frame = frame
    surface.overrideUserInterfaceStyle = dark ? .dark : .light
    surface.isUserInteractionEnabled = false
    surface.accessibilityElementsHidden = true
    super.init()
  }

  func view() -> UIView { surface }
}

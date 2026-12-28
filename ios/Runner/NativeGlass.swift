import Flutter
import UIKit

/// Only the material is native. Flutter owns gestures, labels and accessibility.
final class NativeGlassFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    NativeGlassView(
      frame: frame, viewId: viewId, messenger: messenger,
      options: args as? [String: Any]
    )
  }
}

private final class NativeGlassView: NSObject, FlutterPlatformView {
  private let surface: UIVisualEffectView
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger,
    options: [String: Any]?
  ) {
    if #available(iOS 26.0, *) {
      surface = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
    } else {
      surface = RoundedMaterialView(effect: UIBlurEffect(style: .systemMaterial))
    }
    channel = FlutterMethodChannel(
      name: "com.flutify/native_glass_\(viewId)", binaryMessenger: messenger
    )
    surface.frame = frame
    surface.isUserInteractionEnabled = false
    surface.accessibilityElementsHidden = true
    super.init()
    apply(options)
    // A new radius or brightness changes the live view. Replacing it would
    // blink the glass whenever the theme or the picture below changes.
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.apply(call.arguments as? [String: Any])
      result(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  private func apply(_ options: [String: Any]?) {
    let radius = CGFloat(options?["radius"] as? Double ?? 0)
    if #available(iOS 26.0, *) {
      surface.cornerConfiguration = .capsule(maximumRadius: radius)
    } else {
      (surface as? RoundedMaterialView)?.maximumRadius = radius
    }
    surface.overrideUserInterfaceStyle =
      options?["dark"] as? Bool ?? false ? .dark : .light
  }

  func view() -> UIView { surface }
}

/// The system material before iOS 26, with the same corners as the glass: the
/// given radius, but never more than half the shorter side.
private final class RoundedMaterialView: UIVisualEffectView {
  var maximumRadius: CGFloat = 0 {
    didSet { setNeedsLayout() }
  }

  override init(effect: UIVisualEffect?) {
    super.init(effect: effect)
    layer.cornerCurve = .continuous
    clipsToBounds = true
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    layer.cornerRadius = min(maximumRadius, min(bounds.width, bounds.height) / 2)
  }
}

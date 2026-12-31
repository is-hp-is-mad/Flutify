import Foundation
class FlutterMethodCall { var method = ""; var arguments: Any? }
typealias FlutterResult = (Any?) -> Void
protocol FlutterBinaryMessenger {}
let FlutterMethodNotImplemented = NSObject()
class FlutterMethodChannel {
  init(name: String, binaryMessenger: FlutterBinaryMessenger) {}
  func setMethodCallHandler(_ h: ((FlutterMethodCall, @escaping FlutterResult) -> Void)?) {}
  func invokeMethod(_ m: String, arguments: Any?) {}
}

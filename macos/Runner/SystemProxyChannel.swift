import CFNetwork
import Cocoa
import FlutterMacOS

/// MethodChannel `flutify/system_proxy` (Dart side:
/// lib/services/network/system_proxy_channel.dart).
///
/// GUI apps do not inherit the shell's http_proxy environment variables, so
/// the Dart side reads "System Settings → Network → Proxies" through this
/// channel. Only simple types are returned (Bool / Int / String / String
/// array):
///
///   getSystemProxySettings → {
///     httpEnabled: Bool, httpHost: String, httpPort: Int,
///     httpsEnabled: Bool, httpsHost: String, httpsPort: Int,
///     socksEnabled: Bool, socksHost: String, socksPort: Int,
///     pacEnabled: Bool, pacUrl: String,
///     exceptions: [String],
///     excludeSimpleHostnames: Bool,
///     ftpPassive: Bool,
///   }
final class SystemProxyChannel {
  static let channelName = "flutify/system_proxy"

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getSystemProxySettings":
        result(systemProxySettings())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// The CFNetworkCopySystemProxySettings dictionary mixes CFNumber /
  /// CFString / CFArray; after bridging to [String: Any], each key is
  /// narrowed to a simple type so CF types are not passed into the codec.
  /// Returns nil on failure: the Dart side then falls back to environment
  /// variables (an empty dictionary would be read as "no proxy" and connect
  /// directly).
  private static func systemProxySettings() -> [String: Any]? {
    guard let proxies = CFNetworkCopySystemProxySettings()?.takeRetainedValue()
      as? [String: Any]
    else {
      return nil
    }

    func flag(_ key: String) -> Bool {
      (proxies[key] as? NSNumber)?.boolValue ?? false
    }
    func host(_ key: String) -> String {
      (proxies[key] as? String) ?? ""
    }
    func port(_ key: String) -> Int {
      (proxies[key] as? NSNumber)?.intValue ?? 0
    }

    return [
      "httpEnabled": flag(kCFNetworkProxiesHTTPEnable as String),
      "httpHost": host(kCFNetworkProxiesHTTPProxy as String),
      "httpPort": port(kCFNetworkProxiesHTTPPort as String),
      "httpsEnabled": flag(kCFNetworkProxiesHTTPSEnable as String),
      "httpsHost": host(kCFNetworkProxiesHTTPSProxy as String),
      "httpsPort": port(kCFNetworkProxiesHTTPSPort as String),
      "socksEnabled": flag(kCFNetworkProxiesSOCKSEnable as String),
      "socksHost": host(kCFNetworkProxiesSOCKSProxy as String),
      "socksPort": port(kCFNetworkProxiesSOCKSPort as String),
      "pacEnabled": flag(kCFNetworkProxiesProxyAutoConfigEnable as String),
      "pacUrl": host(kCFNetworkProxiesProxyAutoConfigURLString as String),
      "exceptions": proxies[kCFNetworkProxiesExceptionsList as String] as? [String] ?? [],
      // macOS has no <local> rule; the equivalent key is given separately
      // ("Exclude simple hostnames" on macOS 10.16+)
      "excludeSimpleHostnames": flag("ExcludeSimpleHostnames"),
      "ftpPassive": flag(kCFNetworkProxiesFTPPassive as String),
    ]
  }
}

import WebKit
final class Probe: NSObject {
  static let shared = Probe(); var web: WKWebView!
  func start(done: @escaping () -> Void) {
    let c = WKWebViewConfiguration(); c.mediaTypesRequiringUserActionForPlayback = []
    #if os(iOS)
    c.allowsInlineMediaPlayback = true
    #endif
    web = WKWebView(frame: .init(x: 0, y: 0, width: 300, height: 300), configuration: c)
    web.load(URLRequest(url: URL(string: "http://127.0.0.1:8124/ap.html")!))
    var n = 0
    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { t in
      n += 1
      self.web.evaluateJavaScript("JSON.stringify(window.result)") { v, e in
        if let s = v as? String, s != "null" { print("ZZ webkit \(s)"); fflush(stdout); t.invalidate(); done() }
        else if n > 20 { print("ZZ webkit timeout \(String(describing: v)) \(String(describing: e))"); fflush(stdout); t.invalidate(); done() }
      }
    }
  }
}

// TEMPORARY: puts the widgets on the home screen and presses their buttons.
import XCTest
final class Tour: XCTestCase {
  let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  static var n = Int(Date().timeIntervalSince1970) % 100000 * 100
  override func setUp() { continueAfterFailure = true }
  func shot(_ name: String) {
    Self.n += 1
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: String(format: "/tmp/tour/ui%08d-%@.png", Self.n, name)))
    print("ZZ shot \(name)")
  }
  let app = XCUIApplication(bundleIdentifier: "com.flutify.music.flutifyApp")
  func home() { XCUIDevice.shared.press(.home); sleep(2) }
  func testPages() {
    for args in [["playing"], ["white", "en"], ["short", "ja"], ["paused"], ["idle"], ["idle", "dark"]] {
      XCUIDevice.shared.appearance = args.contains("dark") ? .dark : .light
      app.launchArguments = args; app.launch(); sleep(4); home(); home()
      for i in 0..<4 { shot("\(args.joined())-p\(i)"); sb.swipeLeft(); sleep(1) }
      home()
    }
    XCUIDevice.shared.appearance = .light
  }
  func edit() -> Bool {
    home(); home(); for _ in 0..<5 { sb.swipeLeft(); sleep(1) }
    sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.66)).press(forDuration: 2.5); sleep(1)
    let edit = sb.buttons["Edit"]
    guard edit.waitForExistence(timeout: 5) else { shot("no-edit"); print("ZZ", sb.debugDescription.suffix(5000)); return false }
    edit.tap(); sleep(1); return true
  }
  func testGallery() {
    app.launchArguments = ["idle"]; app.launch(); sleep(3)
    guard edit() else { return }
    let add = sb.buttons["Add Widget"]
    guard add.waitForExistence(timeout: 5) else { shot("no-add"); return }
    add.tap(); sleep(3)
    let search = sb.searchFields.firstMatch
    guard search.waitForExistence(timeout: 10) else { shot("no-search"); return }
    search.tap(); sleep(1); search.typeText("Flutify"); sleep(3); shot("search")
    let cell = sb.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Flutify'")).allElementsBoundByIndex.filter { $0.isHittable && $0.elementType != .searchField && $0.elementType != .icon }
    print("ZZ cells", cell.map { "\($0.elementType.rawValue) \($0.label) \($0.frame)" })
    guard let c = cell.first else { return }
    c.tap(); sleep(4)
    for i in 0..<10 { shot("gallery\(i)"); sb.swipeLeft(); sleep(2) }
    home(); home()
  }
  func testTinted() {
    app.launchArguments = ["playing"]; app.launch(); sleep(3)
    guard edit() else { return }
    let c = sb.buttons["Customize"]
    guard c.waitForExistence(timeout: 5) else { shot("no-customize"); return }
    c.tap(); sleep(2); shot("customize"); print("ZZ buttons", sb.buttons.allElementsBoundByIndex.map(\.label))
    let t = sb.buttons["Tinted"]; guard t.exists else { return }
    t.tap(); sleep(2); home(); home(); sleep(3)
    for i in 0..<4 { shot("tinted-p\(i)"); sb.swipeLeft(); sleep(1) }
  }
  func rows() -> [String] { sb.buttons.allElementsBoundByIndex.map(\.label) }
  func press(_ what: String, _ name: String) {
    let b = sb.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", what)).firstMatch
    guard b.waitForExistence(timeout: 10) else { print("ZZ no \(what) in", rows()); shot("no-\(name)"); return }
    print("ZZ press", b.label); b.tap(); sleep(6)
    print("ZZ app state", app.state.rawValue, "(3 background, 4 front)"); shot(name)
  }
  /// Presses the buttons of the widgets on the first page (up next, large).
  func testPress() {
    app.launchArguments = ["playing"]
    if ProcessInfo.processInfo.environment["ZZ_APP"] == nil { app.launch(); sleep(3) } else {
      app.activate(); sleep(5); shot("app")
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.551)).tap(); sleep(8); shot("app-playing")
    }
    home(); home(); sleep(2); shot("before"); print("ZZ rows", rows())
    press("2, ", "tap-playing"); print("ZZ rows", rows())
    press("下一首", "next"); print("ZZ rows", rows())
    press("暂停", "pause"); print("ZZ rows", rows())
    press("2, ", "tap-paused"); home(); sleep(3); shot("after-paused"); print("ZZ rows", rows())
    app.terminate(); sleep(3); shot("closed")
    press("暂停", "pause-closed"); sleep(3); shot("pause-closed2"); print("ZZ rows", rows())
    press("1, ", "tap-closed"); sleep(15); shot("tap-closed2"); home(); sleep(3); shot("after-closed"); print("ZZ rows", rows())
  }
}

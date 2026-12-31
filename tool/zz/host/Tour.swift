// TEMPORARY: puts the widgets on the home screen and presses their buttons.
import XCTest
final class Tour: XCTestCase {
  let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  static var n = 0
  func shot(_ name: String) {
    Self.n += 1
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: String(format: "/tmp/tour/ui%02d-%@.png", Self.n, name)))
    print("ZZ shot \(name)")
  }
  func gallery() -> Bool {
    XCUIDevice.shared.press(.home); sleep(2)
    sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76)).press(forDuration: 2.5); sleep(1)
    let edit = sb.buttons["Edit"]
    guard edit.waitForExistence(timeout: 5) else { shot("no-edit"); print("ZZ", sb.debugDescription.prefix(6000)); return false }
    edit.tap(); sleep(1)
    let add = sb.buttons["Add Widget"]
    guard add.waitForExistence(timeout: 5) else { shot("no-add"); return false }
    add.tap(); sleep(3)
    let search = sb.searchFields.firstMatch
    guard search.waitForExistence(timeout: 10) else { shot("no-search"); return false }
    search.tap(); sleep(1); search.typeText("Flutify"); sleep(3)
    let cell = sb.cells.containing(NSPredicate(format: "label CONTAINS 'Flutify'")).firstMatch
    if cell.exists { cell.tap() } else { let t = sb.staticTexts["Flutify"].firstMatch; if t.exists { t.tap() } else { shot("no-cell"); print("ZZ", sb.debugDescription.prefix(6000)); return false } }
    sleep(4); return true
  }
  func testGallery() {
    guard gallery() else { return XCTFail("gallery") }
    for i in 0..<10 { shot("gallery\(i)"); if i == 0 { print("ZZ", sb.debugDescription.prefix(9000)) }; sb.swipeLeft(); sleep(2) }
  }
  func add(_ page: Int) {
    guard gallery() else { return XCTFail("gallery") }
    for _ in 0..<page { sb.swipeLeft(); sleep(1) }
    let b = sb.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).allElementsBoundByIndex.last
    b?.tap(); sleep(3); shot("added\(page)")
    let done = sb.buttons["Done"]; if done.exists { done.tap() } else { XCUIDevice.shared.press(.home) }
    sleep(2); shot("home\(page)")
  }
  func testAdd() { for p in [9, 8, 4] { add(p) } }
  /// Presses what IconState.plist put there.
  func testPress() {
    XCUIDevice.shared.press(.home); sleep(2); shot("before")
    print("ZZ", sb.debugDescription.prefix(12000))
  }
}

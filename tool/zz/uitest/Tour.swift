// TEMPORARY: uses the icon menu, the widget and the Shortcuts app in the simulator.
import XCTest
final class Tour: XCTestCase {
  let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  let app = XCUIApplication(bundleIdentifier: "com.flutify.music.flutifyApp")
  func shot(_ n: String) {
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/tour/\(n).png"))
  }
  func home() { XCUIDevice.shared.press(.home); sleep(2) }
  func start() { continueAfterFailure = true; app.launch(); sleep(35); shot("01-app") }
  func testIsland() {
    start()
    app.open(URL(string: "spotify:track:4cOdK2wGLETKBW3PvgPWqT")!); sleep(8); shot("01b-playing")
    home(); home()
    for i in 0..<4 { sleep(2); shot("01c-island\(i)") }
    let island = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03))
    island.press(forDuration: 1.2); sleep(1); shot("01d-island-open"); home()
    // Lock screen, as shown when pulled down
    board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.0)).press(forDuration: 0.1, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))); sleep(2); shot("01e-lock"); home()
  }
  func testMenu() {
    start(); home(); home()
    let icon = board.icons["Flutify"].firstMatch
    if !icon.waitForExistence(timeout: 3) { board.swipeLeft(); sleep(1) }
    shot("02-home")
    guard icon.exists else { print("ZZ no icon"); return }
    icon.press(forDuration: 1.3); sleep(1); shot("03-icon-menu")
    print("ZZ menu", board.buttons.allElementsBoundByIndex.map(\.label).suffix(12))
    for name in ["搜索", "Search"] where board.buttons[name].exists { board.buttons[name].tap(); break }
    sleep(4); shot("04-search")
    let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    shortcuts.launch(); sleep(6); shot("12-shortcuts")
  }
  func testWidget() {
    start(); app.open(URL(string: "spotify:track:4cOdK2wGLETKBW3PvgPWqT")!); sleep(8)
    home(); home()
    board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 1.8); sleep(1); shot("05-edit")
    let edit = board.buttons["Edit"].firstMatch
    if edit.waitForExistence(timeout: 3) { edit.tap(); sleep(1) }
    let add = board.buttons["Add Widget"].firstMatch
    if add.waitForExistence(timeout: 3) { add.tap(); sleep(3) }
    shot("06-gallery")
    let search = board.searchFields.firstMatch
    if search.waitForExistence(timeout: 5) { search.tap(); search.typeText("Flutify"); sleep(3) }
    shot("07-gallery-search")
    let row = board.collectionViews.cells.containing(NSPredicate(format: "label CONTAINS 'Flutify'")).firstMatch
    let any = row.exists ? row : board.descendants(matching: .any).matching(NSPredicate(format: "label == 'Flutify' AND NOT identifier CONTAINS 'Flutify'")).firstMatch
    if any.exists { any.tap(); sleep(3) }
    shot("08-widget-sizes")
    let addButton = board.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
    if addButton.exists { addButton.tap(); sleep(3) }
    home(); sleep(2); shot("09-widget-home")
    print("ZZ widget buttons", board.buttons.allElementsBoundByIndex.map(\.label).suffix(20))
    for name in ["Pause", "暂停", "Play", "播放"] where board.buttons[name].exists {
      print("ZZ tap", name); board.buttons[name].tap(); sleep(5); shot("10-after-\(name)"); break
    }
    home(); sleep(2); shot("11-widget-again")
  }
}

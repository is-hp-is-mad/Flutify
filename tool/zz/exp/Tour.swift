import XCTest
final class Tour: XCTestCase {
  // Opens the lock screen and leaves it there
  func testLock() {
    XCUIDevice.shared.press(.home); sleep(1)
    XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")); sleep(1)
    XCUIDevice.shared.press(.home); sleep(1)
  }
}

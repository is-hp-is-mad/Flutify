// TEMPORARY: presses the mouse at a point of the screen for some seconds.
import CoreGraphics
import Foundation
let a = CommandLine.arguments.dropFirst().map { Double($0)! }
let p = CGPoint(x: a[0], y: a[1]), src = CGEventSource(stateID: .hidSystemState)
func post(_ t: CGEventType) {
  let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!
  e.setIntegerValueField(.mouseEventClickState, value: 1); e.setDoubleValueField(.mouseEventPressure, value: 1); e.post(tap: .cghidEventTap)
}
post(.mouseMoved); usleep(300_000); post(.leftMouseDown)
let end = Date().addingTimeInterval(a[2])
while Date() < end { usleep(100_000); post(.leftMouseDragged) }
post(.leftMouseUp); usleep(200_000)

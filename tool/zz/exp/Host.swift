import ActivityKit
import SwiftUI
@main struct Host: App {
  init() {
    let kind = ProcessInfo.processInfo.arguments.dropFirst().first ?? "a"
    let wait = Double(ProcessInfo.processInfo.arguments.dropFirst(2).first ?? "25") ?? 25
    let state = ExpAttributes.ContentState(kind: kind, at: Date().addingTimeInterval(wait))
    Task {
      for a in Activity<ExpAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
      do { let a = try Activity.request(attributes: ExpAttributes(), content: .init(state: state, staleDate: nil)); print("ZZ started \(a.id) kind=\(kind) at=\(state.at.timeIntervalSince1970)") }
      catch { print("ZZ failed \(error)") }
      fflush(stdout)
    }
  }
  var body: some Scene { WindowGroup { Text("host") } }
}

import ActivityKit
import Foundation
struct ExpAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable { var kind: String; var at: Date }
}

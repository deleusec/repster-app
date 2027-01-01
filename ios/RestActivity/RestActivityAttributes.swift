import ActivityKit
import Foundation

/// Data of the rest countdown shown on the lock screen and in the Dynamic
/// Island. Compiled into both the app and the RestActivity extension.
@available(iOS 16.2, *)
struct RestActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var startedAt: Date
    var endsAt: Date
    var title: String
    var doneTitle: String
  }
}

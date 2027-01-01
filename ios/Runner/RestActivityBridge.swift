import ActivityKit
import Flutter

/// Lets Dart drive the rest countdown of the lock screen (Live Activity).
@available(iOS 16.2, *)
@MainActor
final class RestActivityBridge {
  static let shared = RestActivityBridge()

  /// Calls run one after the other, so that a quick show/end never ends up
  /// applied in the wrong order.
  private var queue: Task<Void, Never>?

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "repster/rest_activity", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "show":
        guard let state = Self.state(from: call.arguments) else {
          result(
            FlutterError(code: "bad_args", message: "Invalid rest", details: nil))
          return
        }
        self.enqueue { await Self.show(state) }
        result(nil)
      case "end":
        self.enqueue { await Self.endAll() }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // A countdown left behind by an app killed in the middle of a rest.
    enqueue { await Self.endAll() }
  }

  private func enqueue(_ work: @escaping @MainActor () async -> Void) {
    let previous = queue
    queue = Task { @MainActor in
      await previous?.value
      await work()
    }
  }

  private static func state(from arguments: Any?)
    -> RestActivityAttributes.ContentState?
  {
    guard let args = arguments as? [String: Any],
      let startedAt = args["startedAt"] as? NSNumber,
      let endsAt = args["endsAt"] as? NSNumber,
      let title = args["title"] as? String,
      let doneTitle = args["doneTitle"] as? String
    else { return nil }
    return RestActivityAttributes.ContentState(
      startedAt: Date(timeIntervalSince1970: startedAt.doubleValue / 1000),
      endsAt: Date(timeIntervalSince1970: endsAt.doubleValue / 1000),
      title: title,
      doneTitle: doneTitle
    )
  }

  private static func show(_ state: RestActivityAttributes.ContentState) async {
    // Going stale is what switches the display to "rest over".
    let content = ActivityContent(state: state, staleDate: state.endsAt)
    let current = Activity<RestActivityAttributes>.activities.first {
      $0.activityState == .active || $0.activityState == .stale
    }
    if let current {
      await current.update(content)
      return
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    do {
      _ = try Activity.request(
        attributes: RestActivityAttributes(), content: content, pushType: nil)
    } catch {
      NSLog("Rest activity not started: \(error)")
    }
  }

  private static func endAll() async {
    for activity in Activity<RestActivityAttributes>.activities {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }
}

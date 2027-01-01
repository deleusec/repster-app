import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RestActivityBundle: WidgetBundle {
  var body: some Widget {
    RestActivityWidget()
  }
}

struct RestActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RestActivityAttributes.self) { context in
      LockScreenView(state: context.state, isOver: context.isStale)
        .activityBackgroundTint(.black)
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Mark(size: 28)
        }
        DynamicIslandExpandedRegion(.center) {
          Title(state: context.state, isOver: context.isStale)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Countdown(state: context.state, isOver: context.isStale)
            .font(.title2.weight(.bold))
            .frame(width: 84, alignment: .trailing)
        }
        DynamicIslandExpandedRegion(.bottom) {
          RestBar(state: context.state)
        }
      } compactLeading: {
        Mark(size: 18)
      } compactTrailing: {
        Countdown(state: context.state, isOver: context.isStale)
          .font(.caption.weight(.semibold))
          .frame(width: 48, alignment: .trailing)
      } minimal: {
        Mark(size: 16)
      }
      .keylineTint(.repsterRose)
    }
  }
}

private struct LockScreenView: View {
  let state: RestActivityAttributes.ContentState
  let isOver: Bool

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        Mark(size: 30)
        Title(state: state, isOver: isOver)
        Spacer(minLength: 8)
        Countdown(state: state, isOver: isOver)
          .font(.system(size: 34, weight: .bold))
          .frame(width: 130, alignment: .trailing)
      }
      RestBar(state: state)
    }
    .padding(16)
  }
}

private struct Title: View {
  let state: RestActivityAttributes.ContentState
  let isOver: Bool

  var body: some View {
    Text(isOver ? state.doneTitle : state.title)
      .font(.subheadline.weight(.semibold))
      .foregroundColor(.white)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
  }
}

/// Counts down to the end of the rest, then up again once it is over. The
/// system runs it: the app is suspended while the phone is locked.
private struct Countdown: View {
  let state: RestActivityAttributes.ContentState
  let isOver: Bool

  var body: some View {
    HStack(spacing: 0) {
      if isOver {
        Text(verbatim: "-")
      }
      Text(state.endsAt, style: .timer)
        .multilineTextAlignment(.trailing)
    }
    .monospacedDigit()
    .lineLimit(1)
    .minimumScaleFactor(0.6)
    .foregroundColor(isOver ? .repsterRose : .white)
  }
}

private struct RestBar: View {
  let state: RestActivityAttributes.ContentState

  var body: some View {
    ProgressView(
      timerInterval: min(state.startedAt, state.endsAt)...state.endsAt,
      countsDown: true,
      label: { EmptyView() },
      currentValueLabel: { EmptyView() }
    )
    .tint(.repsterRose)
  }
}

private struct Mark: View {
  let size: CGFloat

  var body: some View {
    Image("RepsterMark")
      .resizable()
      .scaledToFit()
      .frame(width: size, height: size)
  }
}

extension Color {
  /// `AppColors.roseGlow` of the Flutter theme.
  fileprivate static let repsterRose = Color(
    red: 244 / 255, green: 63 / 255, blue: 94 / 255)
}

import ActivityKit
import SwiftUI
import WidgetKit

let nurioBlue = Color(red: 0x2F / 255, green: 0x6B / 255, blue: 0xFF / 255)
private let groupSymbol = "person.3.fill"
private let countdownSymbol = "clock.fill"
private let waitingText = "Waiting for your group"

struct EventGroupLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: EventGroupAttributes.self) { context in
            Group {
                if let countdown = context.state.countdown {
                    CountdownLockScreenView(
                        eventTitle: countdown.title ?? context.attributes.eventTitle,
                        countdown: countdown,
                        isStale: context.isPastStaleDate
                    )
                } else {
                    LockScreenView(attributes: context.attributes, state: context.state)
                }
            }
            .activityBackgroundTint(nil)
            .activitySystemActionForegroundColor(nurioBlue)
            .widgetURL(context.state.countdown?.openURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: symbol(for: context.state))
                        .font(.title2)
                        .foregroundStyle(nurioBlue)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        if let countdown = context.state.countdown {
                            Text(countdown.title ?? context.attributes.eventTitle)
                                .font(.headline)
                                .lineLimit(1)
                            CountdownClock(countdown: countdown, isStale: context.isPastStaleDate)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(nurioBlue)
                                .multilineTextAlignment(.center)
                        } else {
                            Text(context.state.groupName ?? waitingText)
                                .font(.headline)
                                .lineLimit(1)
                            Text(context.attributes.eventTitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let countdown = context.state.countdown {
                        CountdownDetails(countdown: countdown)
                    } else if let topic = context.state.topic, !topic.isEmpty {
                        Text(topic)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                }
            } compactLeading: {
                Image(systemName: symbol(for: context.state))
                    .foregroundStyle(nurioBlue)
            } compactTrailing: {
                if let countdown = context.state.countdown {
                    CountdownClock(countdown: countdown, isStale: context.isPastStaleDate)
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 56)
                } else {
                    Text(context.state.groupName ?? "…")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 64)
                }
            } minimal: {
                Image(systemName: symbol(for: context.state))
                    .foregroundStyle(nurioBlue)
            }
            .keylineTint(nurioBlue)
            .widgetURL(context.state.countdown?.openURL)
        }
    }

    private func symbol(for state: EventGroupAttributes.ContentState) -> String {
        state.countdown == nil ? groupSymbol : countdownSymbol
    }
}

private extension ActivityViewContext where Attributes == EventGroupAttributes {
    /// iOS 16.1 has no stale state; the countdown views also check the time.
    var isPastStaleDate: Bool {
        if #available(iOS 16.2, *) { return isStale }
        return false
    }
}

private struct LockScreenView: View {
    let attributes: EventGroupAttributes
    let state: EventGroupAttributes.ContentState

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: groupSymbol)
                .font(.title)
                .foregroundStyle(nurioBlue)

            VStack(alignment: .leading, spacing: 4) {
                Text(attributes.eventTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let groupName = state.groupName, !groupName.isEmpty {
                    Text(groupName)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(waitingText)
                        .font(.headline)
                        .foregroundStyle(.primary)
                }

                if let topic = state.topic, !topic.isEmpty {
                    Text(topic)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

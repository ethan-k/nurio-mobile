import SwiftUI

/// The clock ticks on the phone without a push. When the content goes stale at
/// the start time, the system redraws it as started.
struct CountdownClock: View {
    let countdown: EventCountdown
    let isStale: Bool

    var body: some View {
        if !isStale, let interval = countdown.timerInterval(now: Date()) {
            Text(timerInterval: interval, countsDown: true)
                .monospacedDigit()
        } else {
            Image(systemName: "checkmark")
                .accessibilityLabel(countdown.startedLabel)
        }
    }
}

struct CountdownLockScreenView: View {
    let eventTitle: String
    let countdown: EventCountdown
    let isStale: Bool

    private var isRunning: Bool {
        !isStale && countdown.timerInterval(now: Date()) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eventTitle)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(1)

            CountdownDetails(countdown: countdown)

            if isRunning {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(countdown.startsInLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    CountdownClock(countdown: countdown, isStale: isStale)
                        .font(.title.weight(.bold))
                        .foregroundStyle(nurioBlue)
                }
            } else {
                Text(countdown.startedLabel)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(nurioBlue)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
}

struct CountdownDetails: View {
    let countdown: EventCountdown

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(countdown.when, systemImage: "calendar")
            if let place = countdown.place, !place.isEmpty {
                Label(place, systemImage: "mappin.and.ellipse")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

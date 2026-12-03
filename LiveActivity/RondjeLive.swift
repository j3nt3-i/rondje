import ActivityKit
import SwiftUI
import WidgetKit

// Today's run on the lock screen and in the Dynamic Island. A tap opens Rondje on the route's
// map when the run has one, and on the workout when it has none.

@main
struct RondjeLiveBundle: WidgetBundle {
    var body: some Widget {
        RunLiveActivity()
    }
}

private let lime = Color(red: 0.66, green: 1.0, blue: 0.0)

private func kindColor(_ name: String) -> Color {
    switch name {
    case "easy": .cyan
    case "intervals": .orange
    case "hills": .green
    default: lime
    }
}

private func link(_ a: RunActivityAttributes) -> URL {
    RunActivityAttributes.url(workout: a.workoutID, map: a.hasRoute)
}

struct RunLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunActivityAttributes.self) { context in
            LockScreenRun(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.82))
                .activitySystemActionForegroundColor(lime)
                .widgetURL(link(context.attributes))
        } dynamicIsland: { context in
            let a = context.attributes
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RunIcon(icon: a.icon, color: kindColor(a.tint), size: 44)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.done ? "Gedaan" : "Vandaag")
                            .font(.caption.bold())
                            .foregroundStyle(kindColor(a.tint))
                        Text(a.name)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if a.hasRoute { MapPill() }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(a.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: a.icon)
                    .foregroundStyle(kindColor(a.tint))
            } compactTrailing: {
                if a.hasRoute {
                    Image(systemName: "map.fill")
                        .foregroundStyle(lime)
                } else {
                    Text("Vandaag")
                        .font(.caption2.bold())
                        .foregroundStyle(kindColor(a.tint))
                }
            } minimal: {
                Image(systemName: a.icon)
                    .foregroundStyle(kindColor(a.tint))
            }
            .widgetURL(link(a))
            .keylineTint(kindColor(a.tint))
        }
    }
}

private struct LockScreenRun: View {
    let attributes: RunActivityAttributes
    let state: RunActivityAttributes.ContentState

    var body: some View {
        let color = kindColor(attributes.tint)
        HStack(spacing: 14) {
            RunIcon(icon: state.done ? "checkmark" : attributes.icon, color: color, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.done ? "Gedaan, lekker bezig!" : "Vandaag")
                    .font(.subheadline.bold())
                    .foregroundStyle(color)
                Text(attributes.name)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(attributes.summary)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if attributes.hasRoute { MapPill() }
        }
        .padding(16)
    }
}

private struct RunIcon: View {
    let icon: String
    let color: Color
    let size: CGFloat

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.2), in: Circle())
    }
}

private struct MapPill: View {
    var body: some View {
        Label("Kaart", systemImage: "map.fill")
            .font(.subheadline.bold())
            .foregroundStyle(.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(lime, in: Capsule())
    }
}

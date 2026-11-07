import ActivityKit
import AlarmKit
import SwiftUI
import WidgetKit

@main
struct MusaidiAlarmWidgets: WidgetBundle {
    var body: some Widget { MusaidiAlarmLiveActivity() }
}

struct MusaidiAlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<MusaidiAlarmMetadata>.self) { context in
            HStack(spacing: 16) {
                Image(systemName: "alarm.fill").font(.title)
                VStack(alignment: .leading, spacing: 6) {
                    Text(context.attributes.metadata?.title ?? "منبّه مساعدي").font(.headline)
                    countdown(context.state.mode)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "ar_SA@numbers=latn"))
            .activityBackgroundTint(Color(.secondarySystemBackground))
            .activitySystemActionForegroundColor(.blue)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "alarm.fill").foregroundStyle(.blue) }
                DynamicIslandExpandedRegion(.trailing) { countdown(context.state.mode) }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.attributes.metadata?.title ?? "منبّه مساعدي")
                        .environment(\.layoutDirection, .rightToLeft)
                }
            } compactLeading: {
                Image(systemName: "alarm.fill").foregroundStyle(.blue)
            } compactTrailing: {
                countdown(context.state.mode).frame(maxWidth: 64)
            } minimal: {
                Image(systemName: "alarm.fill")
            }
            .keylineTint(.blue)
        }
    }

    @ViewBuilder private func countdown(_ mode: AlarmPresentationState.Mode) -> some View {
        switch mode {
        case .countdown(let value):
            Text(timerInterval: value.startDate...max(value.startDate, value.fireDate), countsDown: true)
                .monospacedDigit().environment(\.locale, Locale(identifier: "en_US_POSIX"))
                .accessibilityLabel("الوقت المتبقي للغفوة")
        case .paused:
            Text("الغفوة متوقفة")
        case .alert:
            Text("يرن الآن")
        @unknown default:
            Text("منبّه مساعدي")
        }
    }
}

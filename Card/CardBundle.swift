import ActivityKit
import SwiftUI
import WidgetKit

@main struct CardBundle: WidgetBundle {
    @WidgetBundleBuilder var body: some Widget {
        ShiftCardWidget()
        HomeWidget()
    }
}

struct ShiftCardWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftAttributes.self) { context in
            ShiftCard(s: context.state, stale: context.isStale)
                .activityBackgroundTint(Color(hex: 0x111113))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { ShiftCard(s: context.state, stale: context.isStale) }
            } compactLeading: {
                Text("w").bold().foregroundStyle(Color.mint2)
            } compactTrailing: {
                Text(context.state.mode == .need ? "\(context.state.more + 1)" : "✓").bold()
            } minimal: {
                Text(context.state.mode == .need ? "\(context.state.more + 1)" : "w").bold().foregroundStyle(Color.mint2)
            }
        }
    }
}

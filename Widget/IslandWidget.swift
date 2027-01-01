import ActivityKit
import SwiftUI
import WidgetKit

/// 灵动岛和锁屏。画面在 Shared/IslandViews.swift。
struct IslandWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: UsageActivity.self) { context in
            IslandLockView(content: context.state)
                .activityBackgroundTint(Color(hex: 0x06225F))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(context.state.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(context.state.color)
                        IslandAmount(content: context.state, size: 32)
                    }
                    .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandRows(content: context.state)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        IslandBar(content: context.state)
                        IslandFooter(content: context.state)
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
                }
            } compactLeading: {
                IslandRing(content: context.state)
            } compactTrailing: {
                Text(context.state.compact)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(context.state.color)
            } minimal: {
                IslandRing(content: context.state)
            }
            .keylineTint(context.state.color)
        }
    }
}

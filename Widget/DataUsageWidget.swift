import SwiftUI
import WidgetKit

@main
struct DataUsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        DataUsageWidget()
        WaterLevelWidget()
    }
}

struct DataUsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DataUsageWidget", provider: UsageProvider()) { entry in
            UsageWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    Color(uiColor: .secondarySystemGroupedBackground)
                }
        }
        .configurationDisplayName("我的流量")
        .description("看本月还剩多少流量。")
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

/// 整个小组件就是一缸水，剩得越少水位越低。
struct WaterLevelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WaterLevelWidget", provider: UsageProvider()) { entry in
            WaterLevelWidgetView(entry: entry)
        }
        .configurationDisplayName("流量水位")
        .description("剩得越少，水位越低。")
        .supportedFamilies([.systemSmall, .systemMedium])
        // 水要铺满整个小组件，边距由画面自己留。
        .contentMarginsDisabled()
    }
}

private struct WaterLevelWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        switch entry.content {
        case .usage(let summary):
            WaterLevelView(summary: summary, isWide: family == .systemMedium)
                .containerBackground(for: .widget) { WaterBackground(summary: summary) }
        case .message, .loading:
            UsageWidgetView(entry: entry)
                .padding(16)
                .containerBackground(for: .widget) { Color(uiColor: .secondarySystemGroupedBackground) }
        }
    }
}

struct UsageEntry: TimelineEntry {
    enum Content {
        case loading
        case usage(UsageSummary)
        case message(String)
    }

    let date: Date
    let content: Content

    init(date: Date, content: Content) {
        self.date = date
        self.content = content
    }

    init(date: Date, state: SavedState) {
        self.date = date
        content = state.summary.map(Content.usage) ?? .message(state.widgetMessage)
    }
}

struct UsageProvider: TimelineProvider {
    /// 系统大约按这个间隔刷新，具体时间由 iOS 决定。
    private static let interval: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: Date(), content: .loading)
    }

    /// 添加小组件时的预览：只用手机里已有的数据，不联网，也不编数字。
    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        let now = Date()
        completion(UsageEntry(date: now, state: AppEnvironment.loadState(AppEnvironment.makeService(), now: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        Task {
            let service = AppEnvironment.makeService()
            _ = await RefreshCoordinator.shared.refresh(service, .automatic)
            await AlertSender.sendDue(service, fromWidget: true)

            // 多准备一份零点以后的画面，就算系统晚点才刷新，天数和「今天」也不会错。
            let now = Date()
            let midnight = service.calendar.startOfNextDay(after: now)
            let entries = [now, midnight].map { date in
                UsageEntry(date: date, state: AppEnvironment.loadState(service, now: date))
            }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Self.interval))))
        }
    }
}

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        switch entry.content {
        case .usage(let summary):
            switch family {
            case .systemSmall: SmallUsageView(summary: summary)
            case .accessoryRectangular: LockScreenUsageView(summary: summary)
            case .accessoryCircular: LockScreenRingView(summary: summary)
            case .accessoryInline: Text(summary.lockScreenLine)
            default: MediumUsageView(summary: summary)
            }
        case .message(let message):
            switch family {
            case .accessoryRectangular, .accessoryInline: Text(message)
            case .accessoryCircular: Image(systemName: "chart.bar.fill")
            default: WidgetMessageView(message: message)
            }
        case .loading:
            WidgetMessageView(message: "正在读取流量")
                .redacted(reason: .placeholder)
        }
    }
}

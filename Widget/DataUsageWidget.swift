import SwiftUI
import WidgetKit

@main
struct DataUsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        DataUsageWidget()
        SeaWidget()
        TilesWidget()
        RingsWidget()
        IslandWidget()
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

/// 和 App 三种样子配套的小组件，只有颜色和画法不同。
@MainActor
private func styledWidget<Content: View, Background: View>(
    kind: String, name: LocalizedStringKey, about: LocalizedStringKey,
    @ViewBuilder content: @escaping (UsageSummary, SeaSky, Bool) -> Content,
    @ViewBuilder background: @escaping (UsageSummary, SeaSky, Bool) -> Background
) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: UsageProvider()) { entry in
        StyledWidgetView(entry: entry, content: content, background: background)
    }
    .configurationDisplayName(name)
    .description(about)
    .supportedFamilies([.systemSmall, .systemMedium])
    // 颜色要铺满整个小组件，边距由画面自己留。
    .contentMarginsDisabled()
}

struct SeaWidget: Widget {
    var body: some WidgetConfiguration {
        styledWidget(kind: "SeaWidget", name: "深海", about: "流量用得越多，海面越低。天空跟着时间和当地天气变。") {
            SeaWidgetView(summary: $0, sky: $1, isWide: $2)
        } background: { summary, sky, _ in
            SeaWidgetBackground(summary: summary, sky: sky)
        }
    }
}

struct TilesWidget: Widget {
    var body: some WidgetConfiguration {
        styledWidget(kind: "TilesWidget", name: "彩色方块", about: "每个数字一块颜色。") {
            TilesWidgetView(summary: $0, isWide: $2)
        } background: { summary, _, isWide in
            if isWide {
                Color(uiColor: .secondarySystemGroupedBackground)
            } else {
                Rectangle().fill(TilesWidgetView.fill(summary))
            }
        }
    }
}

struct RingsWidget: Widget {
    var body: some WidgetConfiguration {
        styledWidget(kind: "RingsWidget", name: "发光圆环", about: "剩余流量、今天、这个月，三个圆环。") {
            RingsWidgetView(summary: $0, isWide: $2)
        } background: { _, _, _ in
            Color(hex: 0x05070D)
        }
    }
}

private struct StyledWidgetView<Content: View, Background: View>: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry
    @ViewBuilder let content: (UsageSummary, SeaSky, Bool) -> Content
    @ViewBuilder let background: (UsageSummary, SeaSky, Bool) -> Background

    var body: some View {
        switch entry.content {
        case .usage(let summary):
            content(summary, entry.sky, family == .systemMedium)
                .containerBackground(for: .widget) { background(summary, entry.sky, family == .systemMedium) }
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
    var sky = SeaSky()

    init(date: Date, content: Content) {
        self.date = date
        self.content = content
    }

    init(date: Date, state: SavedState, sky: SeaSky) {
        self.date = date
        self.sky = sky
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
        completion(entry(at: now, AppEnvironment.makeService()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        Task {
            let service = AppEnvironment.makeService()
            // 天气查不到也没关系，不能耽误看流量。
            async let sky = AppEnvironment.makeWeather().update()
            _ = await RefreshCoordinator.shared.refresh(service, .automatic)
            _ = await sky
            await AlertSender.sendDue(service, fromWidget: true)

            // 多准备一份零点以后的画面，就算系统晚点才刷新，天数和「今天」也不会错。
            let now = Date()
            let midnight = service.calendar.startOfNextDay(after: now)
            // 中间再准备几份，系统晚点刷新时，天也照样会黑会亮。
            let later = [1.0, 2, 3].map { now.addingTimeInterval($0 * 3600) }
            let entries = ([now, midnight] + later).sorted().map { entry(at: $0, service) }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Self.interval))))
        }
    }
}

private func entry(at date: Date, _ service: RefreshService) -> UsageEntry {
    let sky = (try? service.store.loadSky()) ?? SkyData()
    return UsageEntry(date: date, state: AppEnvironment.loadState(service, now: date), sky: sky.sky(at: date))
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

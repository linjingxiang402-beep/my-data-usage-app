import AppIntents
import Foundation
import WidgetKit

/// 小组件、灵动岛和锁屏上的刷新按钮。也能在「快捷指令」里用。
/// 因为是 LiveActivityIntent，系统会在后台打开 App 来做，所以能重新开始灵动岛的 8 小时。
struct RefreshUsageIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "刷新流量"
    static let description = IntentDescription("读一次最新的流量，更新小组件、灵动岛和锁屏。")

    func perform() async throws -> some IntentResult {
        let service = AppEnvironment.makeService()
        async let sky = AppEnvironment.makeWeather().update()
        _ = await RefreshCoordinator.shared.refresh(service, .widgetButton)
        await Island.show(AppEnvironment.loadState(service), sky: sky.sky(at: Date()))
        // 系统只会重画被点的那个，桌面上别的小组件也要跟着更新。
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

import AppIntents
import WidgetKit

/// 小组件上的刷新按钮。做完以后，系统会自动重画小组件。
struct RefreshUsageIntent: AppIntent {
    static let title: LocalizedStringResource = "刷新流量"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        _ = await RefreshCoordinator.shared.refresh(AppEnvironment.makeService(), .widgetButton)
        // 系统只会重画被点的那个，桌面上别的小组件也要跟着更新。
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

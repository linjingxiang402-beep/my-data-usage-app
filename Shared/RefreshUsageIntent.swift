import AppIntents

/// 小组件上的刷新按钮。做完以后，系统会自动重画小组件。
struct RefreshUsageIntent: AppIntent {
    static let title: LocalizedStringResource = "刷新流量"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        _ = await RefreshCoordinator.shared.refresh(AppEnvironment.makeService(), .widgetButton)
        return .result()
    }
}

import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class HomeModel {
    private(set) var state: SavedState
    private(set) var isBusy = false

    /// 只有截图用的模拟模式才是 nil，这时不联网、不碰钥匙串。
    private let service: RefreshService?

    init() {
        #if DEBUG
        if let demo = UserDefaults.standard.string(forKey: "demo").flatMap(DemoScenario.init(rawValue:)) {
            service = nil
            state = SavedState(hasAccount: demo != .empty, usage: demo.usage, status: demo.status,
                               loginState: .open, now: demo.now)
            return
        }
        #endif
        let service = AppEnvironment.makeService()
        self.service = service
        state = AppEnvironment.loadState(service)
    }

    var isDemo: Bool { service == nil }

    /// App 回到前台：先显示手机里存的，再看要不要读新的。
    func appear() async {
        guard let service, !isBusy else { return }
        state = AppEnvironment.loadState(service)
        guard state.hasAccount else { return }
        await run { await RefreshCoordinator.shared.refreshAutomatically($0) }
    }

    func refresh() async {
        await run { await $0.refresh(.manual) }
    }

    /// 返回 nil 表示登录成功；否则是失败的原因。
    func logIn(_ credentials: Credentials) async -> FetchReport? {
        let outcome = await run { await $0.logIn(credentials) }
        // 登录成功但查流量失败时，也算登录好了，原因在首页显示。
        if case .failed(let report)? = outcome, report.step == .login || report.step == .account { return report }
        return nil
    }

    /// 登录页预先填好的邮箱和手机号，不包括密码。
    func savedLogin() -> (email: String, phone: String) {
        guard let saved = try? service?.vault.loadCredentials() else { return ("", "") }
        return (saved.email, saved.phone)
    }

    /// 返回 false 表示没有清干净。
    func clearEverything() -> Bool {
        guard let service else { return true }
        let cleared = (try? service.clearEverything()) != nil
        state = AppEnvironment.loadState(service)
        WidgetCenter.shared.reloadAllTimelines()
        return cleared
    }

    @discardableResult
    private func run(_ work: (RefreshService) async -> RefreshService.Outcome) async -> RefreshService.Outcome? {
        guard let service, !isBusy else { return nil }
        isBusy = true
        defer { isBusy = false }
        let outcome = await work(service)
        state = AppEnvironment.loadState(service)
        if case .failed(let report) = outcome { state.report = report }
        if outcome != .skipped { WidgetCenter.shared.reloadAllTimelines() }
        return outcome
    }
}

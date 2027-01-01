import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class HomeModel {
    private(set) var state: SavedState
    private(set) var isBusy = false
    /// 手动刷新成功了几次，用来触发震动。
    private(set) var refreshCount = 0
    /// 流量提醒的开关。
    private(set) var alertsOn = false
    private(set) var islandOn = Island.isOn

    /// 海上现在的天空。
    private(set) var sky = SeaSky()
    /// 当地现在的天气，不知道时是 nil。
    private(set) var weather: Weather?
    private(set) var followsWeather = false

    /// 只有截图用的模拟模式才是 nil，这时不联网、不碰钥匙串。
    private let service: RefreshService?
    private let weatherService: WeatherService?
    private let finder = LocationFinder()
    private var isLocating = false

    init() {
        #if DEBUG
        if let demo = UserDefaults.standard.string(forKey: "demo").flatMap(DemoScenario.init(rawValue:)) {
            service = nil
            weatherService = nil
            followsWeather = true
            (sky, weather) = DemoScenario.sky(UserDefaults.standard)
            state = SavedState(hasAccount: demo != .empty, usage: demo.usage, status: demo.status,
                               loginState: .open, now: demo.now)
            return
        }
        #endif
        let service = AppEnvironment.makeService()
        self.service = service
        weatherService = AppEnvironment.makeWeather()
        state = AppEnvironment.loadState(service)
        alertsOn = (try? service.store.loadAlerts().isOn) ?? false
        showSky()
    }

    var isDemo: Bool { service == nil }

    /// App 回到前台：先显示手机里存的，再看要不要读新的。
    func appear() async {
        guard let service, !isBusy else { return }
        state = AppEnvironment.loadState(service)
        await showIsland()
        guard state.hasAccount else { return }
        await run { await RefreshCoordinator.shared.refresh($0, .automatic) }
        // 用户可能在 iPhone 的设置里把通知关掉了，开关要和实际情况一致。
        let isOn = (try? service.store.loadAlerts().isOn) ?? false
        alertsOn = isOn ? await AlertSender.isAllowed() : false
    }

    // MARK: 灵动岛

    func showIsland() async {
        #if DEBUG
        if isDemo, !UserDefaults.standard.bool(forKey: "showIsland") { return }
        #endif
        await Island.show(state, sky: sky)
    }

    /// 返回 false 表示 iPhone 的设置里不允许。
    func setIsland(_ isOn: Bool) async -> Bool {
        guard !isOn || Island.isAllowed else { return false }
        islandOn = isOn
        Island.isOn = isOn
        await showIsland()
        return true
    }

    // MARK: 天气

    /// 照手机里存的天气和现在的时间画天空。
    private func showSky() {
        guard let weatherService else { return }
        let data = (try? weatherService.store.loadSky()) ?? SkyData()
        let now = Date()
        followsWeather = data.isOn == true
        weather = data.weather.flatMap { $0.isUseful(at: now) ? $0 : nil }
        sky = data.sky(at: now)
    }

    /// asks：从来没问过定位时，这次要不要问。返回 false 表示用户不允许定位。
    @discardableResult
    func updateWeather(asks: Bool) async -> Bool {
        showSky()
        #if DEBUG
        // 自动测试时不弹询问框，不然会一直挡着后面的截图。
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return true }
        #endif
        guard let weatherService, !isLocating else { return true }
        let wasOn = (try? weatherService.store.loadSky())?.isOn
        guard wasOn ?? asks else { return true }
        isLocating = true
        defer { isLocating = false }

        let answer = await finder.find()
        // 等用户回答的时候，开关可能已经关了。
        guard (try? weatherService.store.loadSky())?.isOn == wasOn else { return true }
        let before = sky.pictureName
        switch answer {
        case .notAllowed:
            try? weatherService.store.changeSky { $0.turnOff() }
        case .notFound:
            try? weatherService.store.changeSky { $0.isOn = true }
            await weatherService.update()
        case .place(let place):
            try? weatherService.store.changeSky { $0.isOn = true }
            await weatherService.update(place: place)
        }
        showSky()
        await showIsland()
        if sky.pictureName != before { WidgetCenter.shared.reloadTimelines(ofKind: "SeaWidget") }
        return answer != .notAllowed
    }

    func setFollowsWeather(_ isOn: Bool) async -> Bool {
        guard let weatherService else { return true }
        followsWeather = isOn
        guard isOn else {
            try? weatherService.store.changeSky { $0.turnOff() }
            showSky()
            WidgetCenter.shared.reloadTimelines(ofKind: "SeaWidget")
            return true
        }
        try? weatherService.store.changeSky { $0.isOn = true }
        return await updateWeather(asks: true)
    }

    /// App 开着时每分钟来一次。
    func minutePassed() async {
        showSky()
        guard let weatherService, followsWeather, !isLocating else { return }
        await weatherService.update()
        showSky()
    }

    /// 返回 false 表示没能打开，多半是 iPhone 的设置里不允许通知。
    func setAlerts(_ isOn: Bool) async -> Bool {
        guard let service else { return true }
        alertsOn = isOn
        if isOn, !(await AlertSender.askPermission()) {
            alertsOn = false
            return false
        }
        do {
            try service.store.changeAlerts { $0.turn(on: isOn) }
        } catch {
            alertsOn = !isOn
            return false
        }
        // 让小组件马上刷新一次，试发一条提醒。
        if isOn { WidgetCenter.shared.reloadAllTimelines() }
        return true
    }

    func refresh() async {
        if await run({ await $0.refresh(.manual) }) == .updated { refreshCount += 1 }
    }

    enum LoginResult {
        case done
        case codeNeeded(CodeChallenge)
        case failed(FetchReport)
    }

    func logIn(_ credentials: Credentials, answer: CodeAnswer? = nil) async -> LoginResult {
        guard let outcome = await run({ await $0.logIn(credentials, answer: answer) }) else {
            return .failed(FetchReport(step: .login, cause: .loginInProgress))
        }
        switch outcome {
        case .codeNeeded(let challenge): return .codeNeeded(challenge)
        // 登录成功但查流量失败时，也算登录好了，原因在首页显示。
        case .failed(let report) where [.account, .login, .code].contains(report.step): return .failed(report)
        default: return .done
        }
    }

    func codeDestinations(_ challenge: CodeChallenge) async -> Result<[CodeDestination], FetchFailure> {
        #if DEBUG
        if isDemo { return .success(DemoScenario.codeDestinations) }
        #endif
        return await codeStep { await $0.codeDestinations(challenge) }
    }

    func sendCode(_ challenge: CodeChallenge, to destination: CodeDestination) async -> Result<TimeInterval, FetchFailure> {
        await codeStep { await $0.sendCode(challenge, to: destination) }
    }

    private func codeStep<Value>(
        _ work: (RefreshService) async -> Result<Value, FetchFailure>
    ) async -> Result<Value, FetchFailure> {
        guard let service, !isBusy else {
            return .failure(FetchFailure(report: FetchReport(step: .code, cause: .loginInProgress)))
        }
        isBusy = true
        defer { isBusy = false }
        return await work(service)
    }

    /// 登录页预先填好的邮箱和手机号，不包括密码。
    func savedLogin() -> (email: String, phone: String) {
        guard let saved = try? service?.vault.loadCredentials() else { return ("", "") }
        return (saved.email, saved.phone)
    }

    /// 手机里存着这个邮箱的密码，而且上次没说它错，就不用再输一遍。
    func savedPassword(for email: String) -> String? {
        guard state.loginState != .needsPassword, let saved = try? service?.vault.loadCredentials(),
              saved.email == email.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return saved.password
    }

    /// 返回 false 表示没有清干净。
    func clearEverything() -> Bool {
        guard let service else { return true }
        let cleared = (try? service.clearEverything()) != nil
        state = AppEnvironment.loadState(service)
        alertsOn = (try? service.store.loadAlerts().isOn) ?? false
        showSky()
        Task { await showIsland() }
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
        await AlertSender.sendDue(service, fromWidget: false)
        await showIsland()
        return outcome
    }
}

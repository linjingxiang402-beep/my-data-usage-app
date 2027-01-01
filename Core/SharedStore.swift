import Foundation

/// 最近一次读到的数据和每天的记录。
struct UsageData: Codable, Equatable, Sendable {
    var reading: UsageReading?
    var history = UsageHistory()
}

/// 最近一次尝试读取的时间和结果。
struct FetchStatus: Codable, Equatable, Sendable {
    var lastAttemptAt: Date?
    var report: FetchReport?
}

/// 登录保险丝：登录只要没成功一次，就不再自动登录。
struct LoginGuard: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable {
        /// 可以自动登录。
        case open
        /// 正在登录。登录前先写下这个状态，就算中途被系统关掉，也不会再自动试第二次。
        case pending
        /// 结果不清楚（例如超时）。要用户自己点「刷新」才再试。
        case needsTap
        /// 服务器拒绝了账号密码。要用户重新输入密码才再试。
        case needsPassword
        /// 服务器要验证码。要用户自己登录并填验证码。
        case needsCode
    }

    var state: State = .open
    var since: Date?

    static let pendingLimit: TimeInterval = 60

    func isInProgress(at now: Date) -> Bool {
        guard state == .pending, let since else { return false }
        return abs(now.timeIntervalSince(since)) < Self.pendingLimit
    }
}

struct StoreError: Error, Equatable {}

/// App 和小组件都能读写的地方。
protocol SharedStorage: Sendable {
    /// 没有存过返回 nil；存过但读不出来（例如手机还没解锁）要报错。
    func read(_ name: String) throws -> Data?
    func write(_ data: Data, name: String) throws
    func delete(_ name: String) throws
}

/// App Group 共享文件夹。
struct FolderStorage: SharedStorage {
    let directory: URL

    func read(_ name: String) throws -> Data? {
        let url = directory.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func write(_ data: Data, name: String) throws {
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        // 锁屏时小组件也要能读写，但手机开机后没解锁过之前读不到。
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try data.write(to: directory.appendingPathComponent(name), options: options)
    }

    func delete(_ name: String) throws {
        let url = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

/// App 和小组件共用的数据。不含密码、手机号和 token。
struct SharedStore: Sendable {
    let storage: SharedStorage

    private enum Item: String, CaseIterable {
        case usage = "usage.json"
        case status = "status.json"
        case loginGuard = "login-guard.json"
        case alerts = "alerts.json"
        case sky = "sky.json"
    }

    func loadUsage() throws -> UsageData { try load(.usage) ?? UsageData() }

    func saveUsage(_ usage: UsageData) throws { try save(usage, as: .usage) }

    func loadStatus() throws -> FetchStatus { try load(.status) ?? FetchStatus() }

    func saveStatus(_ status: FetchStatus) throws { try save(status, as: .status) }

    func loadGuard() throws -> LoginGuard {
        guard let data = try storage.read(Item.loginGuard.rawValue) else { return LoginGuard() }
        // 看不懂就按最保守的来：不自动登录。
        return (try? JSONDecoder().decode(LoginGuard.self, from: data)) ?? LoginGuard(state: .needsTap)
    }

    func saveGuard(_ loginGuard: LoginGuard) throws { try save(loginGuard, as: .loginGuard) }

    func loadAlerts() throws -> AlertSettings { try load(.alerts) ?? AlertSettings() }

    func changeAlerts(_ change: (inout AlertSettings) -> Void) throws {
        var settings = try loadAlerts()
        change(&settings)
        try save(settings, as: .alerts)
    }

    func loadSky() throws -> SkyData { try load(.sky) ?? SkyData() }

    func changeSky(_ change: (inout SkyData) -> Void) throws {
        var sky = try loadSky()
        change(&sky)
        try save(sky, as: .sky)
    }

    func clear() throws {
        // 开关留着，不然关掉了的天气会自己又打开。位置和天气要清掉。
        let skySwitch = try loadSky().isOn
        for item in Item.allCases { try storage.delete(item.rawValue) }
        if let skySwitch { try changeSky { $0.isOn = skySwitch } }
    }

    /// 读不到要报错，不能当成空的，否则接着保存会把旧记录冲掉。
    /// 内容坏了才当没有记录，重新开始记。
    private func load<T: Decodable>(_ item: Item) throws -> T? {
        guard let data = try storage.read(item.rawValue) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, as item: Item) throws {
        try storage.write(JSONEncoder().encode(value), name: item.rawValue)
    }
}

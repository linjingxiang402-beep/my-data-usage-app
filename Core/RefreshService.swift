import Foundation

/// 读取流量的全过程：拿账号 → 需要时登录 → 查流量 → 保存。App 和小组件都用它。
///
/// 登录规则：每次最多发一个登录请求；只要没成功，就停止自动登录，等用户自己操作。
struct RefreshService: Sendable {
    enum Trigger: Sendable {
        /// 小组件定时刷新，或 App 打开时顺便刷新。
        case automatic
        /// 用户自己点了「刷新」。
        case manual
    }

    enum Outcome: Equatable, Sendable {
        case noAccount
        /// 刚刚读过，不用再读。
        case skipped
        case updated
        case failed(FetchReport)
    }

    /// 自动刷新之间至少隔这么久，避免 App 和小组件先后重复请求。
    static let minimumInterval: TimeInterval = 10 * 60

    let vault: CredentialVault
    let store: SharedStore
    let api: PepephoneAPI
    var calendar = BillingCalendar()
    var now: @Sendable () -> Date = { Date() }

    // MARK: 刷新

    func refresh(_ trigger: Trigger) async -> Outcome {
        do {
            guard let credentials = try vault.loadCredentials() else { return .noAccount }
            var status = try store.loadStatus()
            if trigger == .automatic, let last = status.lastAttemptAt {
                let age = now().timeIntervalSince(last)
                if age >= 0, age < Self.minimumInterval { return .skipped }
            }
            status.lastAttemptAt = now()
            try store.saveStatus(status)
            return try await fetch(credentials, trigger: trigger)
        } catch {
            return finish(deviceFailure(error, step: .account))
        }
    }

    private func fetch(_ credentials: Credentials, trigger: Trigger) async throws -> Outcome {
        if let token = try vault.loadToken() {
            do {
                return try await readUsage(credentials, token: token)
            } catch let failure as FetchFailure {
                guard Self.isTokenRejection(failure.report) else { return finish(failure.report) }
                // token 过期了，丢掉，往下走重新登录一次。
                try vault.saveToken(nil)
            }
        }

        let loginGuard = try store.loadGuard()
        if loginGuard.isInProgress(at: now()) {
            return trigger == .manual
                ? .failed(FetchReport(step: .login, cause: .loginInProgress))
                : .skipped
        }
        let allowed: Bool
        switch loginGuard.state {
        case .open: allowed = true
        case .pending, .needsTap: allowed = trigger == .manual
        case .needsPassword: allowed = false
        }
        guard allowed else { return reportStoppedLogin() }

        do {
            let token = try await attemptLogin(credentials)
            guard try vault.loadCredentials() == credentials else { return .skipped }
            try vault.saveToken(token)
            return try await readUsageAfterLogin(credentials, token: token)
        } catch let failure as FetchFailure {
            return finish(failure.report)
        }
    }

    /// 自动登录已经停了。保留最初那次失败的原因，那才是有用的信息。
    private func reportStoppedLogin() -> Outcome {
        if let report = try? store.loadStatus().report, !report.isSuccess { return .failed(report) }
        return finish(FetchReport(step: .login, cause: .loginStopped))
    }

    // MARK: 用户在登录页提交

    func logIn(_ credentials: Credentials) async -> Outcome {
        do {
            if try store.loadGuard().isInProgress(at: now()) {
                return .failed(FetchReport(step: .login, cause: .loginInProgress))
            }
            var status = try store.loadStatus()
            status.lastAttemptAt = now()
            try store.saveStatus(status)

            let token = try await attemptLogin(credentials)

            // 换了账号，旧账号的记录就不能再用。
            let previous = try vault.loadCredentials()
            if previous?.phone != credentials.phone || previous?.email != credentials.email {
                try store.saveUsage(UsageData())
            }
            try vault.saveCredentials(credentials)
            try vault.saveToken(token)
            return try await readUsageAfterLogin(credentials, token: token)
        } catch let failure as FetchFailure {
            return finish(failure.report)
        } catch {
            return finish(deviceFailure(error, step: .account))
        }
    }

    /// 清除账号、token、流量记录和出错记录。
    func clearEverything() throws {
        // 两边都要清，一边失败也要继续清另一边。
        let vaultResult = Result { try vault.clear() }
        let storeResult = Result { try store.clear() }
        try vaultResult.get()
        try storeResult.get()
    }

    // MARK: 内部步骤

    /// 发一个登录请求，并更新登录保险丝。
    private func attemptLogin(_ credentials: Credentials) async throws -> String {
        let before = try store.loadGuard()
        // 必须先写成功才能登录，否则没法保证「失败一次就停」。
        try store.saveGuard(LoginGuard(state: .pending, since: now()))
        do {
            let token = try await api.logIn(credentials)
            try store.saveGuard(LoginGuard(state: .open))
            return token
        } catch let failure as FetchFailure {
            let after: LoginGuard.State
            switch (failure.report.cause, failure.report.statusCode) {
            case (.offline, _):
                // 请求没发出去，不算登录失败，恢复原来的状态。
                after = before.state == .pending ? .needsTap : before.state
            case (.badStatus, 400?), (.badStatus, 401?), (.badStatus, 403?), (.badStatus, 422?), (.badStatus, 423?):
                after = .needsPassword
            default:
                after = .needsTap
            }
            try store.saveGuard(LoginGuard(state: after, since: now()))
            throw failure
        }
    }

    private func readUsageAfterLogin(_ credentials: Credentials, token: String) async throws -> Outcome {
        do {
            return try await readUsage(credentials, token: token)
        } catch let failure as FetchFailure {
            guard Self.isTokenRejection(failure.report) else { throw failure }
            // 刚登录就不认，再登录也没用。停下来，免得每半小时登录一次。
            try vault.saveToken(nil)
            try store.saveGuard(LoginGuard(state: .needsTap, since: now()))
            var report = failure.report
            report.cause = .tokenRejected
            throw FetchFailure(report: report)
        }
    }

    private func readUsage(_ credentials: Credentials, token: String) async throws -> Outcome {
        let (reading, report) = try await api.consumption(phone: credentials.phone, token: token, now: now())
        // 等回应的时候用户可能换了账号或清除了记录，这时结果要丢掉。
        guard try vault.loadCredentials() == credentials else { return .skipped }
        do {
            var usage = try store.loadUsage()
            usage.reading = reading
            usage.history.record(reading, calendar: calendar)
            try store.saveUsage(usage)
        } catch {
            return finish(deviceFailure(error, step: .save))
        }
        _ = finish(report)
        return .updated
    }

    @discardableResult
    private func finish(_ report: FetchReport) -> Outcome {
        // 状态存不下时，这次的结果仍然会显示在 App 里。
        if var status = try? store.loadStatus() {
            status.report = report
            try? store.saveStatus(status)
        }
        return .failed(report)
    }

    private func deviceFailure(_ error: Error, step: FetchReport.Step) -> FetchReport {
        FetchReport(step: step, cause: .deviceStorage, systemCode: Self.systemCode(error))
    }

    static func systemCode(_ error: Error) -> Int? {
        if let error = error as? VaultError { return error.code }
        return error is StoreError ? nil : (error as NSError).code
    }

    private static func isTokenRejection(_ report: FetchReport) -> Bool {
        report.cause == .badStatus && (report.statusCode == 401 || report.statusCode == 403)
    }
}

/// 同一个程序里同时来的自动刷新只做一次（小号和中号小组件经常一起刷新）。
actor RefreshCoordinator {
    static let shared = RefreshCoordinator()

    private var running: Task<RefreshService.Outcome, Never>?

    func refreshAutomatically(_ service: RefreshService) async -> RefreshService.Outcome {
        if let running { return await running.value }
        let task = Task { await service.refresh(.automatic) }
        running = task
        let outcome = await task.value
        running = nil
        return outcome
    }
}

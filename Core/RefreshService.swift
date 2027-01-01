import Foundation

/// 读取流量的全过程：拿账号 → 需要时续期或登录 → 查流量 → 保存。App 和小组件都用它。
///
/// 登录规则：每次最多发一个登录请求；只要没成功，就停止自动登录，等用户自己操作。
/// 续期不需要密码，不算登录。验证码只在用户自己点了以后才会发。
struct RefreshService: Sendable {
    enum Trigger: Sendable {
        /// 小组件定时刷新，或 App 打开时顺便刷新。
        case automatic
        /// 用户点了小组件上的刷新按钮：马上读。
        /// 登录已经停下时，这里看不到原因，所以不再试，要到 App 里处理。
        case widgetButton
        /// 用户在 App 里点了「刷新」。
        case manual
    }

    enum Outcome: Equatable, Sendable {
        case noAccount
        /// 刚刚读过，不用再读。
        case skipped
        case updated
        /// 要用户填验证码才能继续登录。
        case codeNeeded(CodeChallenge)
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
        do {
            if let session = try vault.loadSession(),
               let outcome = try await readUsage(credentials, renewing: session) { return outcome }
        } catch let failure as FetchFailure {
            return finish(failure.report)
        }
        // 续期的时候用户可能清除了账号，这时不能再拿旧密码去登录。
        guard try vault.loadCredentials() == credentials else { return .skipped }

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
        case .needsPassword, .needsCode: allowed = false
        }
        guard allowed else { return reportStoppedLogin(loginGuard.state) }

        do {
            switch try await attemptLogin(credentials) {
            case .success(let session):
                guard try vault.loadCredentials() == credentials else { return .skipped }
                try vault.saveSession(session)
                return try await readUsageAfterLogin(credentials, session)
            case .codeNeeded:
                return finish(FetchReport(step: .login, cause: .codeRequired))
            }
        } catch let failure as FetchFailure {
            return finish(failure.report)
        }
    }

    /// 自动登录已经停了。保留最初那次失败的原因，那才是有用的信息。
    private func reportStoppedLogin(_ state: LoginGuard.State) -> Outcome {
        if let report = try? store.loadStatus().report, !report.isSuccess { return .failed(report) }
        return finish(FetchReport(step: .login, cause: state == .needsCode ? .codeRequired : .loginStopped))
    }

    // MARK: 用户在登录页提交

    /// 返回 codeNeeded 时，让用户收验证码，再带上 answer 调用一次。
    func logIn(_ credentials: Credentials, answer: CodeAnswer? = nil) async -> Outcome {
        do {
            if try store.loadGuard().isInProgress(at: now()) {
                return .failed(FetchReport(step: .login, cause: .loginInProgress))
            }
            var status = try store.loadStatus()
            status.lastAttemptAt = now()
            try store.saveStatus(status)

            let session: LoginSession
            switch try await attemptLogin(credentials, answer: answer) {
            case .success(let new):
                session = new
            case .codeNeeded(let challenge):
                finish(FetchReport(step: .login, cause: .codeRequired))
                return .codeNeeded(challenge)
            }

            // 换了账号，旧账号的记录就不能再用。
            let previous = try vault.loadCredentials()
            if previous?.phone != credentials.phone || previous?.email != credentials.email {
                try store.saveUsage(UsageData())
                try store.changeAlerts { $0.forgetSent() }
            }
            try vault.saveCredentials(credentials)
            try vault.saveSession(session)
            return try await readUsageAfterLogin(credentials, session)
        } catch let failure as FetchFailure {
            return finish(failure.report)
        } catch {
            return finish(deviceFailure(error, step: .account))
        }
    }

    /// 验证码可以发到哪里。只是查一下，不会发。
    func codeDestinations(_ challenge: CodeChallenge) async -> Result<[CodeDestination], FetchFailure> {
        await codeStep { try await $0.codeDestinations(challenge) }
    }

    /// 发一次验证码。返回过多少秒才能再要。
    func sendCode(_ challenge: CodeChallenge, to destination: CodeDestination) async -> Result<TimeInterval, FetchFailure> {
        await codeStep { try await $0.sendCode(challenge, to: destination) }
    }

    private func codeStep<Value>(_ work: (PepephoneAPI) async throws -> Value) async -> Result<Value, FetchFailure> {
        do {
            return .success(try await work(identifiedAPI()))
        } catch {
            let failure = error as? FetchFailure ?? FetchFailure(report: deviceFailure(error, step: .code))
            finish(failure.report)
            return .failure(failure)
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
    private func attemptLogin(_ credentials: Credentials,
                              answer: CodeAnswer? = nil) async throws -> PepephoneAPI.LoginReply {
        let api = try identifiedAPI()
        let before = try store.loadGuard()
        // 必须先写成功才能登录，否则没法保证「失败一次就停」。
        try store.saveGuard(LoginGuard(state: .pending, since: now()))
        do {
            let reply = try await api.logIn(credentials, answer: answer)
            if case .codeNeeded = reply {
                try store.saveGuard(LoginGuard(state: .needsCode, since: now()))
            } else {
                try store.saveGuard(LoginGuard(state: .open))
            }
            return reply
        } catch let failure as FetchFailure {
            let after: LoginGuard.State
            switch (failure.report.cause, failure.report.statusCode) {
            case (.offline, _):
                // 请求没发出去，不算登录失败，恢复原来的状态。
                after = before.state == .pending ? .needsTap : before.state
            case (.wrongCode, _):
                after = .needsCode
            case (.badStatus, 400?), (.badStatus, 401?), (.badStatus, 403?), (.badStatus, 422?), (.badStatus, 423?):
                // 填验证码这一步，除非明确说密码不对，否则问题在验证码。
                after = answer == nil || failure.report.isWrongPassword ? .needsPassword : .needsCode
            default:
                after = .needsTap
            }
            try store.saveGuard(LoginGuard(state: after, since: now()))
            throw failure
        }
    }

    private func identifiedAPI() throws -> PepephoneAPI {
        var api = api
        api.deviceID = try vault.deviceID()
        return api
    }

    /// 用已有的登录查流量，过期了就先续期。返回 nil 表示这次登录已经没用了，要重新登录。
    private func readUsage(_ credentials: Credentials, renewing saved: LoginSession) async throws -> Outcome? {
        var session = saved
        if saved.isExpiring(at: now()) {
            guard let renewed = try await renew(saved) else { return nil }
            session = renewed
        }
        do {
            return try await readUsage(credentials, session)
        } catch let failure as FetchFailure where Self.isTokenRejection(failure.report) {
            // 刚续过期还是不认，再续也没用。
            guard session == saved, let renewed = try await renew(saved) else {
                if try vault.loadSession() == session { try vault.saveSession(nil) }
                return nil
            }
            session = renewed
        }
        do {
            return try await readUsage(credentials, session)
        } catch let failure as FetchFailure where Self.isTokenRejection(failure.report) {
            if try vault.loadSession() == session { try vault.saveSession(nil) }
            return nil
        }
    }

    /// 续期。返回 nil 表示服务器不让续了。没网、超时这类问题会直接报错，不会改去登录。
    private func renew(_ old: LoginSession) async throws -> LoginSession? {
        do {
            let renewed = try await identifiedAPI().renew(old)
            // 等回应的时候用户可能换了账号或清除了记录，不能用旧账号的凭证盖掉新的。
            let current = try vault.loadSession()
            guard current == old else { return current }
            try vault.saveSession(renewed)
            return renewed
        } catch let failure as FetchFailure where Self.isRefusal(failure.report) {
            // App 和小组件可能正好同时续期。先看看是不是另一边已经换好了。
            let current = try vault.loadSession()
            guard current == old else { return current }
            try vault.saveSession(nil)
            return nil
        }
    }

    private func readUsageAfterLogin(_ credentials: Credentials, _ session: LoginSession) async throws -> Outcome {
        do {
            return try await readUsage(credentials, session)
        } catch let failure as FetchFailure {
            guard Self.isTokenRejection(failure.report) else { throw failure }
            // 刚登录就不认，再登录也没用。停下来，免得每半小时登录一次。
            try vault.saveSession(nil)
            try store.saveGuard(LoginGuard(state: .needsTap, since: now()))
            var report = failure.report
            report.cause = .tokenRejected
            throw FetchFailure(report: report)
        }
    }

    private func readUsage(_ credentials: Credentials, _ session: LoginSession) async throws -> Outcome {
        let (reading, report) = try await identifiedAPI().consumption(phone: credentials.phone, token: session.access,
                                                                      now: now())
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

    /// 服务器明确拒绝，而不是暂时出错或请求太多。
    private static func isRefusal(_ report: FetchReport) -> Bool {
        guard report.cause == .badStatus, let status = report.statusCode else { return false }
        return (400...499).contains(status) && status != 408 && status != 429
    }
}

/// 同一个程序里同时来的刷新只做一次（小号和中号小组件经常一起刷新，按钮也可能连点）。
actor RefreshCoordinator {
    static let shared = RefreshCoordinator()

    private var running: Task<RefreshService.Outcome, Never>?

    func refresh(_ service: RefreshService, _ trigger: RefreshService.Trigger) async -> RefreshService.Outcome {
        if let running {
            let outcome = await running.value
            // 自动刷新可能因为刚读过而跳过，用户点了按钮就要真的去读。
            if trigger == .automatic || outcome != .skipped { return outcome }
        }
        let task = Task { await service.refresh(trigger) }
        running = task
        let outcome = await task.value
        running = nil
        return outcome
    }
}

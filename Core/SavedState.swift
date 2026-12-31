import Foundation

/// 从手机里读出来、可以直接显示的状态。App 和小组件都从这里开始画，不联网。
struct SavedState: Equatable, Sendable {
    var hasAccount: Bool
    var summary: UsageSummary?
    var report: FetchReport?
    var loginState: LoginGuard.State

    var lastFetchFailed: Bool { report?.isSuccess == false }

    /// 光点「刷新」没有用，要打开登录页。
    var needsLoginPage: Bool { lastFetchFailed && (loginState == .needsPassword || loginState == .needsCode) }

    init(hasAccount: Bool, usage: UsageData, status: FetchStatus, loginState: LoginGuard.State, now: Date) {
        self.hasAccount = hasAccount
        self.report = status.report
        self.loginState = loginState
        summary = UsageSummary(usage: usage, lastFetchFailed: status.report?.isSuccess == false, now: now)
    }

    static func load(vault: CredentialVault, store: SharedStore, now: Date) -> SavedState {
        do {
            let hasAccount: Bool
            var problem: FetchReport?
            do {
                hasAccount = try vault.loadCredentials() != nil
            } catch {
                // 读不到钥匙串不等于没登录过，不能让用户以为账号丢了。
                hasAccount = true
                problem = FetchReport(step: .account, cause: .deviceStorage, systemCode: (error as? VaultError)?.code)
            }
            var status = try store.loadStatus()
            if let problem { status.report = problem }
            return SavedState(hasAccount: hasAccount, usage: try store.loadUsage(), status: status,
                              loginState: try store.loadGuard().state, now: now)
        } catch {
            let code = RefreshService.systemCode(error)
            let report = FetchReport(step: .account, cause: .deviceStorage, systemCode: code)
            return SavedState(hasAccount: true, usage: UsageData(), status: FetchStatus(report: report),
                              loginState: .needsTap, now: now)
        }
    }

    /// 没有数据可显示时，小组件上写的话。
    var widgetMessage: String {
        if !hasAccount { return "打开 App，先登录账号" }
        if lastFetchFailed { return "还没读到数据，打开 App 看看原因" }
        return "还没有数据，打开 App 刷新一下"
    }

    /// App 首页的提醒。没有问题时是 nil。
    var warning: String? {
        guard hasAccount, let report, !report.isSuccess else { return nil }
        let start = summary == nil ? "还没读到数据。" : "刚才没读到新数据，下面是上次的。"
        if report.cause == .deviceStorage || report.cause == .offline || report.cause == .loginInProgress {
            return start + report.cause.explanation
        }
        if report.cause == .tokenRejected || report.cause == .blocked {
            let stopped = loginState == .open ? "" : "App 已停止自动登录，点「刷新」会再试一次。"
            return start + report.cause.explanation + stopped
        }
        switch loginState {
        case .needsPassword: return start + "登录没有成功，App 已停止自动登录。请重新输入密码。"
        case .needsCode: return start + "Pepephone 要验证码，App 已停止自动登录。请重新登录一次。"
        case .needsTap, .pending: return start + "登录没有成功，App 已停止自动登录。点「刷新」会再试一次。"
        case .open: return start
        }
    }
}

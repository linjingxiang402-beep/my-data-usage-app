import Foundation
import Testing
@testable import MyDataUsageCore

private struct Setup {
    let vault: MemoryVault
    let store = temporaryStore()
    let server: FakeServer
    let clock = Clock(at(1, 14, 12))

    init(account credentials: Credentials? = someone, token: String? = nil, _ answers: [FakeServer.Answer]) {
        vault = MemoryVault(credentials, token: token)
        server = FakeServer(answers)
    }

    var service: RefreshService {
        let clock = clock
        return RefreshService(vault: vault, store: store, api: PepephoneAPI(transport: server), now: { clock.date })
    }

    func later(_ minutes: Double) { clock.date.addTimeInterval(minutes * 60) }
    var guardState: LoginGuard.State { try! store.loadGuard().state }
}

@Suite struct RefreshTests {
    @Test func 正常登录并保存() async throws {
        let s = Setup(account: nil, [loginOK, usageOK()])
        #expect(await s.service.logIn(someone) == .updated)
        #expect(s.vault.credentials == someone)
        #expect(s.vault.token == "aaa.bbb.ccc")
        #expect(try s.store.loadUsage().reading?.usedMB == 2048)
        #expect(try s.store.loadUsage().reading?.totalMB == 102400)
        #expect(try s.store.loadStatus().report?.isSuccess == true)
        #expect(s.guardState == .open)
    }

    @Test func 没有账号就不联网() async {
        let s = Setup(account: nil, [])
        #expect(await s.service.refresh(.manual) == .noAccount)
        #expect(s.server.requests.isEmpty)
    }

    @Test func token有效时不登录() async {
        let s = Setup(token: "t", [usageOK()])
        #expect(await s.service.refresh(.automatic) == .updated)
        #expect(s.server.logins == 0)
    }

    @Test func token过期时只登录一次() async {
        let s = Setup(token: "old", [.reply(401, "{}"), loginOK, usageOK()])
        #expect(await s.service.refresh(.automatic) == .updated)
        #expect(s.server.logins == 1)
        #expect(s.vault.token == "aaa.bbb.ccc")
    }

    @Test func 刚读过就不重复读() async {
        let s = Setup(token: "t", [usageOK(), usageOK(), usageOK()])
        _ = await s.service.refresh(.automatic)
        s.later(9)
        #expect(await s.service.refresh(.automatic) == .skipped)
        #expect(await s.service.refresh(.manual) == .updated)
        s.later(11)
        #expect(await s.service.refresh(.automatic) == .updated)
        #expect(s.server.reads == 3)
    }

    // MARK: 登录失败一次就停

    @Test func 密码错了以后不再自动登录_手动刷新也不行() async throws {
        for status in [400, 401, 403, 422, 423] {
            let s = Setup([.reply(status, #"{"message":"x"}"#), loginOK, usageOK()])
            _ = await s.service.refresh(.automatic)
            #expect(s.guardState == .needsPassword)
            for _ in 0..<20 {
                s.later(30)
                _ = await s.service.refresh(.automatic)
                _ = await s.service.refresh(.manual)
            }
            #expect(s.server.logins == 1)
            // 出错原因仍然是最初那次。
            #expect(try s.store.loadStatus().report?.statusCode == status)
            // 用户重新输入后恢复。
            #expect(await s.service.logIn(someone) == .updated)
            #expect(s.guardState == .open)
        }
    }

    @Test func 结果不清楚时自动停止_用户点刷新才再试一次() async {
        let unclear: [FakeServer.Answer] = [
            .fail(.unknownOutcome(code: -1001)), .reply(500, ""), .reply(429, ""), .reply(302, ""),
            .reply(200, "<html>"), .reply(200, #"{"otp":1}"#), .reply(404, ""), .reply(403, "<html>403 Forbidden"),
        ]
        for answer in unclear {
            let s = Setup([answer, loginOK, usageOK()])
            _ = await s.service.refresh(.automatic)
            #expect(s.guardState == .needsTap)
            for _ in 0..<20 {
                s.later(30)
                _ = await s.service.refresh(.automatic)
            }
            #expect(s.server.logins == 1)
            #expect(await s.service.refresh(.manual) == .updated)
            #expect(s.server.logins == 2)
        }
    }

    @Test func 没网不算登录失败() async {
        let s = Setup([.fail(.notSent(code: -1009)), loginOK, usageOK()])
        _ = await s.service.refresh(.automatic)
        #expect(s.guardState == .open)
        s.later(30)
        #expect(await s.service.refresh(.automatic) == .updated)
    }

    @Test func 没网不能把已经停下的登录重新打开() async {
        let s = Setup([.reply(500, ""), .fail(.notSent(code: -1009))])
        _ = await s.service.refresh(.automatic)
        _ = await s.service.refresh(.manual)
        #expect(s.guardState == .needsTap)
    }

    @Test func 登录中途被系统关掉_之后不自动再试() async throws {
        let s = Setup([loginOK, usageOK()])
        try s.store.saveGuard(LoginGuard(state: .pending, since: s.clock.date))
        s.later(1)
        for _ in 0..<5 {
            s.later(30)
            _ = await s.service.refresh(.automatic)
        }
        #expect(s.server.logins == 0)
        #expect(await s.service.refresh(.manual) == .updated)
    }

    @Test func 登录前先写下状态() async {
        let s = Setup([loginOK, usageOK()])
        let store = s.store
        s.server.onRequest = { request in
            if request.httpMethod == "POST" { #expect(try! store.loadGuard().state == .pending) }
        }
        _ = await s.service.refresh(.manual)
        #expect(s.server.logins == 1)
    }

    @Test func 另一边正在登录时不同时登录() async throws {
        let s = Setup([loginOK, usageOK()])
        try s.store.saveGuard(LoginGuard(state: .pending, since: s.clock.date))
        #expect(await s.service.refresh(.manual) == .failed(FetchReport(step: .login, cause: .loginInProgress)))
        #expect(await s.service.logIn(someone) == .failed(FetchReport(step: .login, cause: .loginInProgress)))
        #expect(s.server.logins == 0)
    }

    @Test func 存不下状态就不登录() async {
        let server = FakeServer([loginOK, usageOK()])
        let service = RefreshService(vault: MemoryVault(someone), store: SharedStore(storage: BrokenStorage()),
                                     api: PepephoneAPI(transport: server))
        guard case .failed(let report) = await service.refresh(.manual) else { Issue.record("应该失败"); return }
        #expect(report.cause == .deviceStorage)
        #expect(report.systemCode == -34018)
        #expect(server.requests.isEmpty)
    }

    @Test func 刚登录就不认token_不会反复登录() async {
        let s = Setup([loginOK, .reply(403, "{}"), loginOK, usageOK()])
        guard case .failed(let report) = await s.service.refresh(.automatic) else { Issue.record("应该失败"); return }
        #expect(report.cause == .tokenRejected)
        #expect(report.step == .consumption)
        for _ in 0..<10 {
            s.later(30)
            _ = await s.service.refresh(.automatic)
        }
        #expect(s.server.logins == 1)
    }

    @Test func 登录页输错时旧账号不丢() async {
        let s = Setup(token: "t", [.reply(401, "{}"), usageOK()])
        _ = await s.service.logIn(Credentials(email: "other@example.com", password: "x", phone: "600000001"))
        #expect(s.vault.credentials == someone)
        #expect(s.guardState == .needsPassword)
        // 旧 token 还能用来查流量，这不需要登录。
        #expect(await s.service.refresh(.manual) == .updated)
    }

    @Test func 查流量被防护系统挡住时_不会去重新登录() async {
        let s = Setup(token: "t", [.reply(403, "<html>403 Forbidden"), loginOK, usageOK()])
        guard case .failed(let report) = await s.service.refresh(.automatic) else { Issue.record("应该失败"); return }
        #expect(report.cause == .blocked)
        #expect(s.server.logins == 0)
        #expect(s.vault.token == "t")
    }

    // MARK: 数据

    @Test func 失败时保留上次的数据() async throws {
        let s = Setup(token: "t", [usageOK(), .reply(500, "")])
        _ = await s.service.refresh(.manual)
        let before = try s.store.loadUsage()
        s.later(30)
        _ = await s.service.refresh(.automatic)
        #expect(try s.store.loadUsage() == before)
        #expect(try s.store.loadStatus().report?.statusCode == 500)
    }

    @Test func 换账号会清掉旧记录_同账号不会() async throws {
        let s = Setup(token: "t", [usageOK(), loginOK, usageOK(usedMB: 3000), loginOK, usageOK(usedMB: 9000)])
        _ = await s.service.refresh(.manual)
        s.later(60)
        _ = await s.service.logIn(someone)
        #expect(try s.store.loadUsage().history.days.last?.usedMB == 952)
        s.later(60)
        _ = await s.service.logIn(Credentials(email: someone.email, password: "x", phone: "600000001"))
        #expect(try s.store.loadUsage().history.days.map(\.usedMB) == [0])
    }

    @Test func 读取途中清除账号_结果要丢掉() async throws {
        let s = Setup(token: "t", [usageOK()])
        let vault = s.vault, store = s.store
        s.server.onRequest = { _ in try! vault.clear(); try! store.clear() }
        #expect(await s.service.refresh(.manual) == .skipped)
        #expect(try s.store.loadUsage() == UsageData())
        #expect(s.vault.token == nil)
    }

    @Test func 登录途中清除账号_token不会留下() async throws {
        let s = Setup([loginOK, usageOK()])
        let vault = s.vault
        s.server.onRequest = { _ in try! vault.clear() }
        #expect(await s.service.refresh(.manual) == .skipped)
        #expect(s.vault.token == nil)
        #expect(s.server.reads == 0)
    }

    @Test func 清除后什么都不剩() async throws {
        let s = Setup(token: "t", [usageOK()])
        _ = await s.service.refresh(.manual)
        try s.service.clearEverything()
        #expect(s.vault.credentials == nil && s.vault.token == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: s.store.folder.path).isEmpty)
    }

    @Test func 钥匙串出错会说明编号() async {
        let s = Setup(token: "t", [])
        s.vault.error = VaultError(code: -34018)
        #expect(await s.service.refresh(.manual)
            == .failed(FetchReport(step: .account, cause: .deviceStorage, systemCode: -34018)))
    }

    @Test func 文件坏了不会崩溃_登录按保守处理() async throws {
        let s = Setup([loginOK])
        for name in ["usage.json", "status.json", "login-guard.json"] {
            try Data("坏".utf8).write(to: s.store.folder.appendingPathComponent(name))
        }
        _ = await s.service.refresh(.automatic)
        #expect(s.server.logins == 0)
    }

    @Test func 两个小组件同时刷新只请求一次() async {
        let s = Setup(token: "t", [usageOK(), usageOK()])
        s.server.delay = 200_000_000
        let coordinator = RefreshCoordinator()
        let service = s.service
        async let a = coordinator.refreshAutomatically(service)
        async let b = coordinator.refreshAutomatically(service)
        let results = await [a, b]
        #expect(s.server.reads == 1)
        #expect(results.contains(.updated))
    }
}

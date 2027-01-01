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
        #expect(s.vault.session == LoginSession(access: "aaa.bbb.ccc", refresh: "long.one"))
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

    @Test func 自动刷新跳过时_点按钮照样去读() async {
        let s = Setup(token: "t", [usageOK(), usageOK()])
        _ = await s.service.refresh(.automatic)
        let coordinator = RefreshCoordinator(), service = s.service
        async let automatic = coordinator.refresh(service, .automatic)
        async let button = coordinator.refresh(service, .widgetButton)
        _ = await automatic
        #expect(await button == .updated)
        #expect(s.server.reads == 2)
    }

    @Test func 点小组件上的刷新会马上读_但不会重新开始已经停下的登录() async {
        let s = Setup(token: "t", [usageOK(), usageOK()])
        _ = await s.service.refresh(.automatic)
        s.later(1)
        #expect(await s.service.refresh(.widgetButton) == .updated)
        // 点完以后系统马上会再刷新一次小组件，这次不用再读。
        #expect(await s.service.refresh(.automatic) == .skipped)
        #expect(s.server.reads == 2)

        let stopped = Setup([.reply(500, ""), loginOK, usageOK()])
        _ = await stopped.service.refresh(.automatic)
        for _ in 0..<5 { _ = await stopped.service.refresh(.widgetButton) }
        #expect(stopped.server.logins == 1)
        #expect(stopped.guardState == .needsTap)
    }

    // MARK: 续期

    @Test func token过期时先续期_不用登录() async {
        let s = Setup(token: "old", [refused, renewOK, usageOK()])
        #expect(await s.service.refresh(.automatic) == .updated)
        #expect(s.server.logins == 0)
        #expect(s.vault.session == LoginSession(access: "new.access", refresh: "new.long"))
        #expect(s.server.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer new.access")
    }

    @Test func 快过期就提前续期() async {
        let s = Setup([renewOK, usageOK()])
        s.vault.session = LoginSession(access: jwt(expiringAt: s.clock.date), refresh: "long")
        #expect(await s.service.refresh(.automatic) == .updated)
        #expect(s.server.paths == ["/v1/auth/refresh", "/v1/consumption/600000000"])
    }

    @Test func 不能续期了才登录_而且只登录一次() async {
        let s = Setup(token: "old", [refused, refused, loginOK, usageOK()])
        #expect(await s.service.refresh(.automatic) == .updated)
        #expect(s.server.logins == 1)
        #expect(s.vault.session?.access == "aaa.bbb.ccc")
    }

    @Test func 续期后还是不认_只登录一次就停() async {
        let s = Setup(token: "old", [refused, renewOK, refused, loginOK, refused])
        guard case .failed(let report) = await s.service.refresh(.automatic) else { Issue.record("应该失败"); return }
        #expect(report.cause == .tokenRejected)
        #expect(s.server.renewals == 1 && s.server.logins == 1)
        #expect(s.guardState == .needsTap)
    }

    @Test func 续期时没网或服务器出错_不会改去登录() async {
        for answer in [.fail(.notSent(code: -1009)), .fail(.unknownOutcome(code: -1001)), .reply(500, "{}"),
                       .reply(429, "{}"), .reply(403, "<html>")] as [FakeServer.Answer] {
            let s = Setup(token: "old", [refused, answer, loginOK, usageOK()])
            guard case .failed(let report) = await s.service.refresh(.automatic) else { Issue.record("应该失败"); return }
            #expect(report.step == .renew)
            #expect(s.server.logins == 0)
            #expect(s.vault.session?.access == "old")
        }
    }

    @Test func 小组件和App同时续期_用对方换好的() async {
        let s = Setup(token: "old", [refused, refused, usageOK()])
        let vault = s.vault, other = LoginSession(access: "other", refresh: "other-long")
        s.server.onRequest = { if $0.url!.path.hasSuffix("/refresh") { vault.session = other } }
        #expect(await s.service.refresh(.automatic) == .updated)
        #expect(s.vault.session == other)
        #expect(s.server.logins == 0)
    }

    @Test func 续期途中换了账号_不会盖掉新账号的凭证() async {
        let s = Setup(token: "old", [refused, renewOK, usageOK()])
        let vault = s.vault, new = LoginSession(access: "new-account", refresh: nil)
        s.server.onRequest = {
            guard $0.url!.path.hasSuffix("/refresh") else { return }
            vault.credentials = Credentials(email: "other@example.com", password: "x", phone: "600000001")
            vault.session = new
        }
        #expect(await s.service.refresh(.automatic) == .skipped)
        #expect(s.vault.session == new)
    }

    @Test func 续期途中清除账号_不会再登录() async {
        for answer in [renewOK, refused] {
            let s = Setup(token: "old", [refused, answer, loginOK, usageOK()])
            let vault = s.vault
            s.server.onRequest = { if $0.url!.path.hasSuffix("/refresh") { try! vault.clear() } }
            #expect(await s.service.refresh(.automatic) == .skipped)
            #expect(s.server.logins == 0)
            #expect(s.vault.session == nil)
        }
    }

    // MARK: 验证码

    @Test func 填验证码登录的全过程() async throws {
        let s = Setup(account: nil, [
            codeNeeded, .reply(200, #"{"notifiers":[{"type":"sms","to":"6*****000","id":"default"}]}"#),
            .reply(200, #"{"nextIn":60}"#), loginOK, usageOK(),
        ])
        guard case .codeNeeded(let challenge) = await s.service.logIn(someone) else { Issue.record("应该要验证码"); return }
        #expect(s.guardState == .needsCode)
        #expect(s.vault.credentials == nil && s.vault.session == nil)
        #expect(try s.store.loadStatus().report?.cause == .codeRequired)

        let destinations = try await s.service.codeDestinations(challenge).get()
        #expect(s.server.codesSent == 0)
        #expect(try await s.service.sendCode(challenge, to: destinations[0]).get() == 60)
        #expect(s.server.codesSent == 1)

        #expect(await s.service.logIn(someone, answer: CodeAnswer("123456", for: challenge)) == .updated)
        #expect(s.vault.credentials == someone)
        #expect(s.guardState == .open)
        // 每次都用同一个设备编号，服务器才认得出来。
        #expect(Set(s.server.requests.map { $0.value(forHTTPHeaderField: "X-Device-Id") }) == [s.vault.device])
    }

    @Test func 要验证码时不会自动登录_也不会自动发短信() async throws {
        let s = Setup(token: "old", [refused, refused, codeNeeded])
        guard case .failed(let report) = await s.service.refresh(.automatic) else { Issue.record("应该失败"); return }
        #expect(report.cause == .codeRequired)
        for _ in 0..<20 {
            s.later(30)
            _ = await s.service.refresh(.automatic)
            _ = await s.service.refresh(.manual)
        }
        #expect(s.server.logins == 1)
        #expect(s.server.codesSent == 0)
        #expect(try s.store.loadStatus().report?.cause == .codeRequired)
    }

    @Test func 验证码填错不会自动再试() async throws {
        for answer in [wrongCode, codeNeeded] {
            let s = Setup(account: nil, [codeNeeded, answer, loginOK, usageOK()])
            guard case .codeNeeded(let challenge) = await s.service.logIn(someone) else { Issue.record("应该要验证码"); return }
            let code = CodeAnswer("123456", for: challenge)
            guard case .failed(let report) = await s.service.logIn(someone, answer: code) else { Issue.record("应该失败"); return }
            #expect(report.cause == .wrongCode)
            #expect(report.step == .code)
            #expect(s.guardState == .needsCode)
            #expect(s.server.logins == 2)
            #expect(await s.service.logIn(someone, answer: code) == .updated)
        }
    }

    @Test func 密码不对和要验证码能分清() async throws {
        let s = Setup(account: nil, [wrongPassword])
        guard case .failed(let report) = await s.service.logIn(someone) else { Issue.record("应该失败"); return }
        #expect(report.isWrongPassword)
        #expect(report.serverCode == 20004)
        #expect(s.guardState == .needsPassword)
    }

    @Test func 验证码过程不留下临时凭证和号码() async throws {
        let s = Setup(account: nil, [
            codeNeeded, .reply(500, #"{"notifiers":[{"type":"sms","to":"600000000","id":"600000000"}],"x":"temporary"}"#),
        ])
        guard case .codeNeeded(let challenge) = await s.service.logIn(someone) else { Issue.record("应该要验证码"); return }
        _ = await s.service.codeDestinations(challenge)
        #expect(try s.store.loadStatus().report?.step == .code)
        for file in try FileManager.default.contentsOfDirectory(at: s.store.folder, includingPropertiesForKeys: nil) {
            let text = try String(contentsOf: file, encoding: .utf8)
            for secret in ["temporary", "600000000", "example.com"] { #expect(!text.contains(secret)) }
        }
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
            if request.url!.path == "/v1/auth" { #expect(try! store.loadGuard().state == .pending) }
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
        #expect(s.vault.session?.access == "t")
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
        #expect(s.vault.session == nil)
    }

    @Test func 登录途中清除账号_token不会留下() async throws {
        let s = Setup([loginOK, usageOK()])
        let vault = s.vault
        s.server.onRequest = { _ in try! vault.clear() }
        #expect(await s.service.refresh(.manual) == .skipped)
        #expect(s.vault.session == nil)
        #expect(s.server.reads == 0)
    }

    @Test func 清除后什么都不剩() async throws {
        let s = Setup(token: "t", [usageOK()])
        _ = await s.service.refresh(.manual)
        try s.service.clearEverything()
        #expect(s.vault.credentials == nil && s.vault.session == nil && s.vault.device == nil)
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
        async let a = coordinator.refresh(service, .automatic)
        async let b = coordinator.refresh(service, .automatic)
        let results = await [a, b]
        #expect(s.server.reads == 1)
        #expect(results.contains(.updated))
    }
}

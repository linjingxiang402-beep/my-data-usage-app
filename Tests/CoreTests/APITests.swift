import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import MyDataUsageCore

private func failure(_ body: () async throws -> Void) async -> FetchReport? {
    do { try await body(); return nil } catch { return (error as? FetchFailure)?.report }
}

@Suite struct APITests {
    @Test func 登录请求的地址和内容正确() async throws {
        let server = FakeServer([loginOK])
        let reply = try await PepephoneAPI(transport: server, deviceID: "device").logIn(someone)
        #expect(reply == .success(LoginSession(access: "aaa.bbb.ccc", refresh: "long.one")))
        let request = try #require(server.requests.first)
        #expect(request.url?.absoluteString == "https://services.pepephone.com/v1/auth")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-Device-Id") == "device")
        #expect(request.value(forHTTPHeaderField: "X-2FA-Code") == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let body = try JSONValue.parse(#require(request.httpBody))
        #expect(body == .object(["email": .string(someone.email), "password": .string(someone.password),
                                 "source": .string("ECARE_WEB"), "keepSession": .bool(true)]))
    }

    @Test func 旧的jwt字段也认() async throws {
        let api = PepephoneAPI(transport: FakeServer([.reply(200, #"{"jwt":"aaa.bbb.ccc"}"#)]))
        #expect(try await api.logIn(someone) == .success(LoginSession(access: "aaa.bbb.ccc", refresh: nil)))
    }

    @Test func 收验证码的地址和内容正确() async throws {
        let server = FakeServer([
            codeNeeded,
            .reply(200, #"""
            {"notifiers":[{"type":"email","to":"t***@example.com","id":"default"},{"type":"sms","to":"6*****000","id":"default"},
                          {"type":"sms","to":"","id":12},{"type":"fax","id":"x"}]}
            """#),
            .reply(200, #"{"nextIn":60,"codeTtl":300}"#),
            loginOK,
        ])
        let api = PepephoneAPI(transport: server)
        guard case .codeNeeded(let challenge) = try await api.logIn(someone) else { Issue.record("应该要验证码"); return }
        let destinations = try await api.codeDestinations(challenge)
        #expect(destinations.map(\.title) == ["邮箱", "短信（尾号 000）", "短信"])
        #expect(try await api.sendCode(challenge, to: destinations[1]) == 60)
        _ = try await api.logIn(someone, answer: CodeAnswer("123456", for: challenge))

        #expect(server.paths == ["/v1/auth", "/v1/otp/v2/notifiers/login", "/v1/otp/sms/login/default", "/v1/auth"])
        for request in server.requests[1...2] {
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer temporary")
        }
        let last = server.requests[3]
        #expect(last.value(forHTTPHeaderField: "X-2FA-Code") == "123456")
        #expect(last.value(forHTTPHeaderField: "X-2FA-Scope") == "login")
        #expect(last.httpBody.flatMap(JSONValue.parse) == server.requests[0].httpBody.flatMap(JSONValue.parse))
    }

    @Test func 服务器给的编号不能改变请求地址() async throws {
        let server = FakeServer([.reply(200, "{}")])
        let challenge = CodeChallenge(token: "t", scope: "a/b?c")
        _ = try await PepephoneAPI(transport: server)
            .sendCode(challenge, to: CodeDestination(kind: .sms, reference: "../x#y"))
        #expect(server.requests.first?.url?.absoluteString
            == "https://services.pepephone.com/v1/otp/sms/a%2Fb%3Fc/%2E%2E%2Fx%23y")
    }

    @Test func 发验证码失败要说清楚() async {
        let cases: [(FakeServer.Answer, FetchReport.Cause)] = [
            (.reply(429, #"{"error":{"code":10110}}"#), .codeTooOften),
            (.reply(400, #"{"error":{"code":10112}}"#), .codeUnavailable),
            (.reply(500, "{}"), .badStatus),
            (.fail(.unknownOutcome(code: -1001)), .noResponse),
        ]
        for (answer, cause) in cases {
            let api = PepephoneAPI(transport: FakeServer([answer]))
            let report = await failure {
                _ = try await api.sendCode(CodeChallenge(token: "t", scope: "login"), to: CodeDestination(kind: .sms, reference: "a"))
            }
            #expect(report?.step == .code)
            #expect(report?.cause == cause)
        }
        for body in ["{}", #"{"notifiers":[]}"#, #"{"notifiers":{}}"#] {
            let api = PepephoneAPI(transport: FakeServer([.reply(200, body)]))
            let report = await failure { _ = try await api.codeDestinations(CodeChallenge(token: "t", scope: "login")) }
            #expect(report?.cause == .unexpectedFields)
        }
    }

    @Test func 续期的地址正确_没给新的长期凭证就留着旧的() async throws {
        let server = FakeServer([renewOK, .reply(200, #"{"accessToken":"b"}"#)])
        let api = PepephoneAPI(transport: server)
        let old = LoginSession(access: "a", refresh: "long")
        #expect(try await api.renew(old) == LoginSession(access: "new.access", refresh: "new.long"))
        #expect(try await api.renew(old) == LoginSession(access: "b", refresh: "long"))
        let request = try #require(server.requests.first)
        #expect(request.url?.absoluteString == "https://services.pepephone.com/v1/auth/refresh")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer long")
        #expect(request.httpBody == Data("{}".utf8))
    }

    @Test func 能看出凭证什么时候过期() {
        let now = at(1, 14)
        func token(_ seconds: Double) -> LoginSession {
            LoginSession(access: jwt(expiringAt: now.addingTimeInterval(seconds)), refresh: nil)
        }
        #expect(token(30).isExpiring(at: now))
        #expect(token(-30).isExpiring(at: now))
        #expect(!token(600).isExpiring(at: now))
        for unknown in ["", "abc", "a.b.c", "a.e30.c"] {
            #expect(!LoginSession(access: unknown, refresh: nil).isExpiring(at: now))
        }
    }

    @Test func 验证码只收6位数字() {
        let challenge = CodeChallenge(token: "t", scope: "login")
        #expect(CodeAnswer("012345", for: challenge) != nil)
        for bad in ["", "12345", "1234567", "12345a", "１２３４５６", "12 456"] {
            #expect(CodeAnswer(bad, for: challenge) == nil, "\(bad)")
        }
    }

    @Test func 优先用官网现在的流量字段() throws {
        // 数字来自开源项目 ha-pepephone 的示例回应：两种算法结果一样。
        let shared = #""data":{"national":{"total":4293,"consumed":1588.89},"rlah":{"total":4293,"consumed":10}}"#
        let older = #""dataFlat":4096,"dataConsumeAll":1588.89,"dataConsumeRoamingRlah":10,"bundles":[{"data":197}]"#
        for body in ["{\(shared)}", "{\(older)}", "{\(shared),\(older)}"] {
            let (reading, _) = try PepephoneAPI.readConsumption(JSONValue.parse(Data(body.utf8))!, now: at(1, 14))
            #expect(reading.totalMB == 4293)
            #expect(reading.usedMB == 1598.89)
        }
        // 新字段不完整时退回旧字段；都不完整才报错，并且两边缺什么都写出来。
        let partial = #"{"data":{"national":{"total":1}},\#(older)}"#
        #expect(try PepephoneAPI.readConsumption(JSONValue.parse(Data(partial.utf8))!, now: at(1, 14)).0.totalMB == 4293)
        let broken = JSONValue.parse(Data(#"{"data":{"national":{"total":1,"consumed":2}},"dataFlat":-1}"#.utf8))!
        do {
            _ = try PepephoneAPI.readConsumption(broken, now: at(1, 14))
            Issue.record("应该报错")
        } catch let error as FetchFailure {
            #expect(error.report.missingFields == ["data.rlah.consumed", "dataConsumeAll", "dataConsumeRoamingRlah"])
            #expect(error.report.malformedFields == ["dataFlat"])
        }
    }

    @Test func 查流量请求带上token() async throws {
        let server = FakeServer([usageOK()])
        _ = try await PepephoneAPI(transport: server).consumption(phone: "600000000", token: "abc", now: at(1, 14))
        let request = try #require(server.requests.first)
        #expect(request.url?.absoluteString == "https://services.pepephone.com/v1/consumption/600000000")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
        #expect(request.httpBody == nil)
    }

    @Test func 总量和已用的算法和原项目一致() throws {
        let json = JSONValue.parse(Data(#"""
        {"dataFlat": 40960, "bundles": [{"data": 10240, "name": "x"}, {"data": 512.5}],
         "dataConsumeAll": 3000, "dataConsumeRoamingRlah": 72}
        """#.utf8))!
        let (reading, report) = try PepephoneAPI.readConsumption(json, now: at(1, 14))
        #expect(reading.totalMB == 51712.5)
        #expect(reading.usedMB == 3072)
        #expect(report.isSuccess)
        #expect(report.receivedFields.contains("bundles[].data"))
    }

    @Test func 没有额外流量包也能算() throws {
        for bundles in ["", #""bundles": [],"#, #""bundles": null,"#] {
            let json = JSONValue.parse(Data(#"{\#(bundles) "dataFlat": 1024, "dataConsumeAll": 1, "dataConsumeRoamingRlah": 0}"#.utf8))!
            #expect(try PepephoneAPI.readConsumption(json, now: at(1, 14)).0.totalMB == 1024)
        }
    }

    @Test func 字段少了或变了要报错而不是当成零() async {
        let cases: [(String, [String], [String])] = [
            (#"{"dataConsumeAll":1,"dataConsumeRoamingRlah":0}"#, ["dataFlat"], []),
            (#"{"dataFlat":1,"dataConsumeRoamingRlah":0}"#, ["dataConsumeAll"], []),
            (#"{"dataFlat":"1","dataConsumeAll":1,"dataConsumeRoamingRlah":0}"#, [], ["dataFlat"]),
            (#"{"dataFlat":-1,"dataConsumeAll":1,"dataConsumeRoamingRlah":0}"#, [], ["dataFlat"]),
            (#"{"dataFlat":true,"dataConsumeAll":1,"dataConsumeRoamingRlah":0}"#, [], ["dataFlat"]),
            (#"{"dataFlat":1,"bundles":[{"mb":1}],"dataConsumeAll":1,"dataConsumeRoamingRlah":0}"#, ["bundles[].data"], []),
            (#"{"dataFlat":1,"bundles":{},"dataConsumeAll":1,"dataConsumeRoamingRlah":0}"#, [], ["bundles"]),
        ]
        for (body, missing, malformed) in cases {
            let api = PepephoneAPI(transport: FakeServer([.reply(200, body)]))
            let report = await failure { _ = try await api.consumption(phone: "600000000", token: "t", now: at(1, 14)) }
            #expect(report?.cause == .unexpectedFields)
            #expect(report?.missingFields == missing)
            #expect(report?.malformedFields == malformed)
        }
    }

    /// 数字来自开源项目 ha-pepephone 的示例回应：套餐 4096，上月留下 197，旧的先扣完。
    private func usage(national: String = #"{"total":4293,"consumed":1588.89}"#, rlah: Double = 0,
                       plan: String = #"{"total":4096,"consumed":1391.89}"#, planRoaming: Double = 0,
                       bundles: String? = gm) throws -> UsageReading {
        let list = bundles.map { #","bundles":\#($0)"# } ?? ""
        let body = #"""
        {"data":{"national":\#(national),"rlah":{"total":4293,"consumed":\#(rlah)},"flatNational":\#(plan),
         "flatRlah":{"total":4096,"consumed":\#(planRoaming)}\#(list)}}
        """#
        return try PepephoneAPI.readConsumption(#require(JSONValue.parse(Data(body.utf8))), now: at(1, 14)).0
    }

    private static let gm = #"[{"type":"GM","dataTotal":197,"consumptionNational":197,"consumptionRlah":0}]"#

    @Test func 分清上月留下和本月套餐_加起来等于总量() throws {
        let reading = try usage()
        let parts = try #require(reading.parts)
        #expect(parts.carried == .init(totalMB: 197, usedMB: 197))
        #expect(parts.plan == .init(totalMB: 4096, usedMB: 1391.89))
        #expect(parts.other == .init())
        #expect(reading.totalMB == parts.carried.totalMB + parts.plan.totalMB)
    }

    @Test func 没有上月留下的和有其他流量包() throws {
        let none = try usage(national: #"{"total":4096,"consumed":1391.89}"#, bundles: "[]")
        #expect(none.parts?.carried == .init())
        #expect(none.parts?.plan.totalMB == 4096)

        let gift = #"[{"type":"GM","dataTotal":197,"consumptionNational":197,"consumptionRlah":0},{"type":"PV","dataTotal":1024,"consumptionNational":0,"consumptionRlah":0}]"#
        let more = try usage(national: #"{"total":5317,"consumed":1588.89}"#, bundles: gift)
        #expect(more.parts?.carried.totalMB == 197)
        #expect(more.parts?.other == .init(totalMB: 1024, usedMB: 0))
    }

    @Test func 在欧盟漫游用掉的也算进去() throws {
        let roaming = #"[{"type":"GM","dataTotal":197,"consumptionNational":97,"consumptionRlah":100}]"#
        let reading = try usage(national: #"{"total":4293,"consumed":1488.89}"#, rlah: 150, planRoaming: 50, bundles: roaming)
        #expect(reading.usedMB == 1638.89)
        #expect(reading.parts?.carried.usedMB == 197)
        #expect(reading.parts?.plan.usedMB == 1441.89)
    }

    @Test func 分不清时只给总量() throws {
        let unclear: [UsageReading] = try [
            usage(bundles: nil), usage(bundles: "null"), usage(bundles: "{}"),
            // 上月那份没算进总量，或者已用对不上。
            usage(national: #"{"total":4096,"consumed":1588.89}"#), usage(national: #"{"total":4293,"consumed":900}"#),
            usage(plan: "{}"), usage(plan: #"{"total":-1,"consumed":0}"#),
            usage(bundles: #"[{"dataTotal":197,"consumptionNational":197,"consumptionRlah":0}]"#),
            usage(bundles: #"[{"type":"GM","dataTotal":197}]"#),
            // 一份用掉的比它自己还多。
            usage(plan: #"{"total":4096,"consumed":1088.89}"#,
                  bundles: #"[{"type":"GM","dataTotal":197,"consumptionNational":500,"consumptionRlah":0}]"#),
        ]
        for reading in unclear {
            #expect(reading.parts == nil)
            #expect(reading.totalMB > 0)
        }
    }

    @Test func 登录回应里没有凭证() async {
        let api = PepephoneAPI(transport: FakeServer([.reply(200, #"{"otpRequired":true,"channel":"SMS"}"#)]))
        let report = await failure { _ = try await api.logIn(someone) }
        #expect(report == FetchReport(step: .login, cause: .unexpectedFields, statusCode: 200,
                                      missingFields: ["accessToken"], receivedFields: ["channel", "otpRequired"]))
    }

    @Test func 各种失败都能分清() async {
        let cases: [(FakeServer.Answer, FetchReport.Cause, Int?, Int?)] = [
            (.reply(401, #"{"error":"no"}"#), .badStatus, 401, nil),
            (.reply(503, "<html>"), .badStatus, 503, nil),
            (.reply(403, #"{"error":{"code":1}}"#), .badStatus, 403, nil),
            (.reply(403, "<!doctype html><title>403</title>"), .blocked, 403, nil),
            (.reply(302, ""), .redirected, 302, nil),
            (.reply(200, "<html>hola</html>"), .notJSON, 200, nil),
            (.reply(200, "[]"), .notJSON, 200, nil),
            (.reply(204, ""), .notJSON, 204, nil),
            (.fail(.notSent(code: -1009)), .offline, nil, -1009),
            (.fail(.unknownOutcome(code: -1001)), .noResponse, nil, -1001),
        ]
        for (answer, cause, status, system) in cases {
            let api = PepephoneAPI(transport: FakeServer([answer]))
            let report = await failure { _ = try await api.logIn(someone) }
            #expect(report?.step == .login)
            #expect(report?.cause == cause)
            #expect(report?.statusCode == status)
            #expect(report?.systemCode == system)
        }
    }
}

@Suite struct PrivacyTests {
    @Test func 只允许联系一个服务器() {
        #expect(AllowedServer.permits(URL(string: "https://services.pepephone.com/v1/auth")))
        for bad in ["http://services.pepephone.com/v1/auth", "https://pepephone.com/v1/auth",
                    "https://services.pepephone.com.evil.com/", "https://evil.com/services.pepephone.com",
                    "https://services.pepephone.com@evil.com/", "https://services.pepephone.com:8443/"] {
            #expect(!AllowedServer.permits(URL(string: bad)), "\(bad)")
        }
        #expect(!AllowedServer.permits(nil))
    }

    @Test func 别的地址根本不会发送() async {
        await #expect(throws: TransportError.forbiddenAddress) {
            _ = try await URLSessionTransport().send(URLRequest(url: URL(string: "https://example.com/")!))
        }
    }

    @Test func 不跟随跳转() async {
        let session = URLSession(configuration: .ephemeral)
        let original = URL(string: "https://services.pepephone.com/v1/auth")!
        let task = session.dataTask(with: original)
        let response = HTTPURLResponse(url: original, statusCode: 307, httpVersion: nil, headerFields: nil)!
        let next: URLRequest? = await withCheckedContinuation { continuation in
            RedirectBlocker().urlSession(session, task: task, willPerformHTTPRedirection: response,
                                         newRequest: URLRequest(url: URL(string: "https://evil.com/")!)) {
                continuation.resume(returning: $0)
            }
        }
        #expect(next == nil)
    }

    @Test func 出错报告里没有个人信息() async throws {
        // 服务器把手机号当字段名、把邮箱写进错误提示，报告里都不能出现。
        let body = #"""
        {"600000000": {"dataFlat": 1}, "test@example.com": 1, "message": "usuario test@example.com 600000000",
         "line_600000000": 2, "error": {"code": 7, "detail": "not-a-real-password"}}
        """#
        for status in [200, 401] {
            let vault = MemoryVault(someone, token: "secret-token")
            let store = temporaryStore()
            let service = RefreshService(vault: vault, store: store,
                                         api: PepephoneAPI(transport: FakeServer(Array(repeating: .reply(status, body), count: 3))))
            _ = await service.refresh(.manual)
            let report = try #require(try store.loadStatus().report)
            #expect(report.receivedFields.contains("error.detail"))
            #expect(report.receivedFields.contains(FieldNames.hidden))
            for file in try FileManager.default.contentsOfDirectory(at: store.folder, includingPropertiesForKeys: nil) {
                let text = try String(contentsOf: file, encoding: .utf8)
                for secret in ["600000000", "example.com", "not-a-real-password", "secret-token", "usuario"] {
                    #expect(!text.contains(secret), "\(file.lastPathComponent) 里出现了 \(secret)")
                }
            }
        }
    }

    @Test func 打印账号和凭证时不显示内容() {
        let challenge = CodeChallenge(token: "hidden-token", scope: "hidden-scope")
        let secrets: [Any] = [someone, LoginSession(access: "hidden-a", refresh: "hidden-b"), challenge,
                              CodeAnswer("123456", for: challenge)!]
        for secret in secrets {
            var dumped = ""
            dump(secret, to: &dumped)
            for text in ["\(secret)", String(reflecting: secret), dumped] {
                for word in ["example", "password", "600", "hidden", "123456"] { #expect(!text.contains(word)) }
            }
        }
    }

    @Test func 服务器错误编号放不下手机号() async {
        for (body, code) in [(#"{"error":{"code":20004}}"#, 20004), (#"{"error":{"code":600000000}}"#, nil),
                             (#"{"error":{"code":"600000000"}}"#, nil), (#"{"error":"x"}"#, nil)] as [(String, Int?)] {
            let api = PepephoneAPI(transport: FakeServer([.reply(400, body)]))
            #expect(await failure { _ = try await api.logIn(someone) }?.serverCode == code)
        }
    }

    @Test func 字段名过滤() {
        #expect(FieldNames.sanitize("dataConsumeAll") == "dataConsumeAll")
        #expect(FieldNames.sanitize("data5g") == "data5g")
        for bad in ["600000000", "a@b.com", "tel34600000000", "名字", "", "two words", String(repeating: "a", count: 41)] {
            #expect(FieldNames.sanitize(bad) == FieldNames.hidden)
        }
    }
}

@Suite struct CredentialsTests {
    @Test func 手机号的各种写法() {
        for good in ["600000000", "600 00 00 00", "+34 600000000", "0034600000000", "34600000000", "600-000-000"] {
            #expect(Credentials.normalizedPhone(good) == "600000000", "\(good)")
        }
        for bad in ["", "60000000", "6000000000", "60000000a", "+44600000000", "６００００００００", "600000/00"] {
            #expect(Credentials.normalizedPhone(bad) == nil, "\(bad)")
        }
    }

    @Test func 输入检查() {
        func check(_ email: String, _ password: String, _ phone: String) -> Credentials.InputProblem? {
            if case .failure(let error) = Credentials.normalized(email: email, password: password, phone: phone) {
                return error.problem
            }
            return nil
        }
        #expect(check(" test@example.com ", " p w ", "600000000") == nil)
        #expect(check("test", "p", "600000000") == .email)
        #expect(check("@example.com", "p", "600000000") == .email)
        #expect(check("test@example.com", "", "600000000") == .password)
        #expect(check("test@example.com", "p", "123") == .phone)
        // 密码里的空格不能擅自去掉。
        #expect((try? Credentials.normalized(email: "a@b.c", password: " p ", phone: "600000000").get())?.password == " p ")
    }
}

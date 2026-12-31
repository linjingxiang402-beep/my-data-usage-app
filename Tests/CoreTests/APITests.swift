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
        let token = try await PepephoneAPI(transport: server).logIn(someone)
        #expect(token == "aaa.bbb.ccc")
        let request = try #require(server.requests.first)
        #expect(request.url?.absoluteString == "https://services.pepephone.com/v1/auth")
        #expect(request.httpMethod == "POST")
        let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
        #expect(body == ["email": someone.email, "password": someone.password, "source": "ECARE_WEB"])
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

    @Test func 登录回应里没有jwt() async {
        let api = PepephoneAPI(transport: FakeServer([.reply(200, #"{"otpRequired":true,"channel":"SMS"}"#)]))
        let report = await failure { _ = try await api.logIn(someone) }
        #expect(report == FetchReport(step: .login, cause: .unexpectedFields, statusCode: 200,
                                      missingFields: ["jwt"], receivedFields: ["channel", "otpRequired"]))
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
                                         api: PepephoneAPI(transport: FakeServer([.reply(status, body), .reply(status, body)])))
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

    @Test func 打印账号时不显示内容() {
        var dumped = ""
        dump(someone, to: &dumped)
        for text in ["\(someone)", String(reflecting: someone), dumped] {
            #expect(!text.contains("example") && !text.contains("password") && !text.contains("600"))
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

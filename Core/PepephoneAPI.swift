import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 一次读取到的累计流量，单位 MB（和接口一致）。
struct UsageReading: Codable, Equatable, Sendable {
    var totalMB: Double
    var usedMB: Double
    var takenAt: Date
    /// 分不清时是 nil。
    var parts: UsageParts?

    var remainingMB: Double { max(0, totalMB - usedMB) }
}

/// 总量由哪几份组成。三份加起来就是总量。
struct UsageParts: Codable, Equatable, Sendable {
    struct Part: Codable, Equatable, Sendable {
        var totalMB = 0.0
        var usedMB = 0.0

        var remainingMB: Double { max(0, totalMB - usedMB) }
    }

    /// 上个月没用完留下来的。
    var carried = Part()
    /// 本月套餐自带的。
    var plan = Part()
    /// 别的流量包，例如周年赠送。
    var other = Part()
}

/// Pepephone 的非官方接口。
///
/// 登录和查流量的地址来自 github.com/cpina/pepephone-data（MIT 许可，2020 年）；
/// 验证码、续期和现在的流量字段，是照着官网客户中心自己的网页代码做的（2026 年 12 月）。
struct PepephoneAPI: Sendable {
    enum LoginReply: Equatable, Sendable {
        case success(LoginSession)
        case codeNeeded(CodeChallenge)
    }

    /// 官网把这些编号都当成「要验证码」或「验证码不对」。
    private static let codeErrors: Set<Int> = [10078, 10079, 10142, 10147, 10149, 10214]

    let transport: HTTPTransport
    var deviceID: String?

    // MARK: 登录

    /// 登录一次。只发一个请求，失败不重试。
    /// 服务器要验证码时，拿到验证码后带上 answer 再调用一次。
    func logIn(_ credentials: Credentials, answer: CodeAnswer? = nil) async throws -> LoginReply {
        struct Body: Encodable {
            let email: String
            let password: String
            let source = "ECARE_WEB"
            /// 官网登录页的「保持登录」。
            let keepSession = true
        }
        let step: FetchReport.Step = answer == nil ? .login : .code
        var request = request("POST", ["auth"])
        request.httpBody = try JSONEncoder().encode(Body(email: credentials.email, password: credentials.password))
        if let answer {
            request.setValue(answer.code, forHTTPHeaderField: "X-2FA-Code")
            request.setValue(answer.scope, forHTTPHeaderField: "X-2FA-Scope")
        }

        let (status, json) = try await send(request, step: step)
        if (400...499).contains(status), let json {
            if answer == nil, let challenge = Self.challenge(in: json) { return .codeNeeded(challenge) }
            if answer != nil, Self.challenge(in: json) != nil || Self.codeErrors.contains(Self.serverCode(json) ?? 0) {
                throw FetchFailure(report: Self.report(step, .wrongCode, status, json))
            }
        }
        return .success(try Self.session(in: Self.accept(status, json, step: step), step: step))
    }

    /// 用上次登录留下的凭证换新的，不需要密码和验证码。
    func renew(_ session: LoginSession) async throws -> LoginSession {
        var request = request("POST", ["auth", "refresh"], bearer: session.refresh ?? session.access)
        request.httpBody = Data("{}".utf8)
        let (status, json) = try await send(request, step: .renew)
        var renewed = try Self.session(in: Self.accept(status, json, step: .renew), step: .renew)
        renewed.refresh = renewed.refresh ?? session.refresh
        return renewed
    }

    // MARK: 验证码

    func codeDestinations(_ challenge: CodeChallenge) async throws -> [CodeDestination] {
        let request = request("GET", ["otp", "v2", "notifiers", challenge.scope], bearer: challenge.token)
        let (status, reply) = try await send(request, step: .code)
        let json = try Self.accept(status, reply, step: .code)
        var report = Self.report(.code, .unexpectedFields, status, json)
        guard case .array(let items)? = json.object?["notifiers"] else {
            report.missingFields = ["notifiers"]
            throw FetchFailure(report: report)
        }
        let destinations = items.compactMap(CodeDestination.init)
        guard !destinations.isEmpty else {
            report.malformedFields = ["notifiers"]
            throw FetchFailure(report: report)
        }
        return destinations
    }

    /// 让服务器发验证码。返回过多少秒才能再要一次。
    func sendCode(_ challenge: CodeChallenge, to destination: CodeDestination) async throws -> TimeInterval {
        var path = ["otp", destination.kind.rawValue, challenge.scope]
        if !destination.reference.isEmpty { path.append(destination.reference) }
        let (status, json) = try await send(request("GET", path, bearer: challenge.token), step: .code)
        guard (200...299).contains(status) else {
            switch json.flatMap(Self.serverCode) {
            case 10110?: throw FetchFailure(report: Self.report(.code, .codeTooOften, status, json))
            case 10112?: throw FetchFailure(report: Self.report(.code, .codeUnavailable, status, json))
            default: _ = try Self.accept(status, json, step: .code)
            }
            return 0
        }
        guard case .number(let seconds)? = json?.object?["nextIn"], (0...3600).contains(seconds) else { return 30 }
        return seconds
    }

    // MARK: 流量

    /// 查流量。成功时也带回字段名，方便核对接口。
    func consumption(phone: String, token: String, now: Date) async throws -> (UsageReading, FetchReport) {
        let (status, reply) = try await send(request("GET", ["consumption", phone], bearer: token), step: .consumption)
        return try Self.readConsumption(Self.accept(status, reply, step: .consumption), now: now)
    }

    static func readConsumption(_ json: JSONValue, now: Date) throws -> (UsageReading, FetchReport) {
        var report = report(.consumption, .ok, 200, json)
        // 官网现在用的字段。
        var current = FieldReader(json)
        if json.object?["data"] != nil {
            let total = current.megabytes("data", "national", "total")
            let used = current.megabytes("data", "national", "consumed") + current.megabytes("data", "rlah", "consumed")
            if current.isClean {
                return (UsageReading(totalMB: total, usedMB: used, takenAt: now,
                                     parts: parts(json, total: total, used: used)), report)
            }
        }
        // 2020 年那个项目用的字段，算出来应该一样。
        var older = FieldReader(json)
        let total = older.megabytes("dataFlat") + older.sum(of: "data", inEach: "bundles")
        let used = older.megabytes("dataConsumeAll") + older.megabytes("dataConsumeRoamingRlah")
        if older.isClean {
            return (UsageReading(totalMB: total, usedMB: used, takenAt: now), report)
        }
        report.cause = .unexpectedFields
        report.missingFields = current.missing.union(older.missing).sorted()
        report.malformedFields = current.malformed.union(older.malformed).sorted()
        throw FetchFailure(report: report)
    }

    /// 官网把 GM 类型（AcumulaMegas）写成「上个月累积的」，把 flatNational 写成「套餐的」。
    /// 有一项看不懂，或者加起来和总数对不上，就返回 nil，不去猜。
    private static func parts(_ json: JSONValue, total: Double, used: Double) -> UsageParts? {
        guard case .array(let bundles)? = json.object?["data"]?.object?["bundles"] else { return nil }
        var root = FieldReader(json)
        var parts = UsageParts()
        parts.plan.totalMB = root.megabytes("data", "flatNational", "total")
        parts.plan.usedMB = root.megabytes("data", "flatNational", "consumed") + root.megabytes("data", "flatRlah", "consumed")
        guard root.isClean else { return nil }

        for bundle in bundles {
            guard case .string(let type)? = bundle.object?["type"] else { return nil }
            var fields = FieldReader(bundle)
            let part = type == "GM" ? \UsageParts.carried : \UsageParts.other
            parts[keyPath: part].totalMB += fields.megabytes("dataTotal")
            parts[keyPath: part].usedMB += fields.megabytes("consumptionNational") + fields.megabytes("consumptionRlah")
            guard fields.isClean else { return nil }
        }

        // 允许差 0.01 GB 以内，只是四舍五入的误差。
        let all = [parts.carried, parts.plan, parts.other]
        let addsUp = abs(all.map(\.totalMB).reduce(0, +) - total) < 10 && abs(all.map(\.usedMB).reduce(0, +) - used) < 10
        let isSensible = all.allSatisfy { $0.usedMB < $0.totalMB + 10 }
        return addsUp && isSensible ? parts : nil
    }

    // MARK: 发请求、看回应

    private func request(_ method: String, _ path: [String], bearer: String? = nil) -> URLRequest {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let joined = path.map { $0.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }.joined(separator: "/")
        var request = URLRequest(url: URL(string: "https://\(AllowedServer.host)/v1/\(joined)")!)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if method == "POST" { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let deviceID { request.setValue(deviceID, forHTTPHeaderField: "X-Device-Id") }
        return request
    }

    private func send(_ request: URLRequest, step: FetchReport.Step) async throws -> (Int, JSONValue?) {
        do {
            let reply = try await transport.send(request)
            return (reply.statusCode, JSONValue.parse(reply.body))
        } catch TransportError.notSent(let code) {
            throw FetchFailure(report: FetchReport(step: step, cause: .offline, systemCode: code))
        } catch TransportError.unknownOutcome(let code) {
            throw FetchFailure(report: FetchReport(step: step, cause: .noResponse, systemCode: code))
        } catch {
            throw FetchFailure(report: FetchReport(step: step, cause: .noResponse))
        }
    }

    /// 成功的回应原样返回，其他的都变成说得清原因的错误。
    private static func accept(_ status: Int, _ json: JSONValue?, step: FetchReport.Step) throws -> JSONValue {
        let cause: FetchReport.Cause
        switch status {
        case 200...299:
            if let json, json.object != nil { return json }
            throw FetchFailure(report: FetchReport(step: step, cause: .notJSON, statusCode: status))
        case 300...399: cause = .redirected
        case 403 where json?.object == nil: cause = .blocked
        default: cause = .badStatus
        }
        throw FetchFailure(report: report(step, cause, status, json))
    }

    private static func report(_ step: FetchReport.Step, _ cause: FetchReport.Cause, _ status: Int,
                               _ json: JSONValue?) -> FetchReport {
        FetchReport(step: step, cause: cause, statusCode: status, serverCode: json.flatMap(serverCode),
                    receivedFields: json.map(FieldNames.collect) ?? [])
    }

    private static func serverCode(_ json: JSONValue) -> Int? {
        guard case .number(let number)? = json.object?["error"]?.object?["code"],
              let code = Int(exactly: number), (0..<1_000_000).contains(code) else { return nil }
        return code
    }

    private static func challenge(in json: JSONValue) -> CodeChallenge? {
        guard let token = text(json.object?["accessToken"]), let scope = text(json.object?["scope"]) else { return nil }
        return CodeChallenge(token: token, scope: scope)
    }

    private static func session(in json: JSONValue, step: FetchReport.Step) throws -> LoginSession {
        // 以前的回应里叫 jwt。
        let field = json.object?["accessToken"] ?? json.object?["jwt"]
        if let access = text(field) {
            return LoginSession(access: access, refresh: text(json.object?["refreshToken"]))
        }
        var report = report(step, .unexpectedFields, 200, json)
        if field == nil { report.missingFields = ["accessToken"] } else { report.malformedFields = ["accessToken"] }
        throw FetchFailure(report: report)
    }

    /// 能放进请求头的一段文字：不为空，没有空格、换行和特殊字符。
    private static func text(_ value: JSONValue?) -> String? {
        guard case .string(let text)? = value, !text.isEmpty,
              text.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { return nil }
        return text
    }
}

/// 从回应里取流量数字，并记下哪些字段没有、哪些内容不对。
private struct FieldReader {
    private let root: JSONValue
    private(set) var missing = Set<String>()
    private(set) var malformed = Set<String>()

    init(_ root: JSONValue) { self.root = root }

    var isClean: Bool { missing.isEmpty && malformed.isEmpty }

    mutating func megabytes(_ path: String...) -> Double {
        let value = path.reduce(Optional(root)) { $0?.object?[$1] }
        return number(value, name: path.joined(separator: "."))
    }

    /// 没有这个列表表示没有额外流量包，原项目也是这样处理的。
    mutating func sum(of field: String, inEach list: String) -> Double {
        guard let value = root.object?[list], value != .null else { return 0 }
        guard case .array(let items) = value else {
            malformed.insert(list)
            return 0
        }
        return items.reduce(0) { $0 + number($1.object?[field], name: "\(list)[].\(field)") }
    }

    private mutating func number(_ value: JSONValue?, name: String) -> Double {
        guard let value else {
            missing.insert(name)
            return 0
        }
        // 负数可能表示「不限量」之类的特殊含义，不能当成普通数字算。
        guard case .number(let number) = value, number.isFinite, number >= 0 else {
            malformed.insert(name)
            return 0
        }
        return number
    }
}

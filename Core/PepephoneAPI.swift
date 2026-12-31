import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 一次读取到的累计流量，单位 MB（和接口一致）。
struct UsageReading: Codable, Equatable, Sendable {
    var totalMB: Double
    var usedMB: Double
    var takenAt: Date

    var remainingMB: Double { max(0, totalMB - usedMB) }
}

/// Pepephone 的两个非官方接口。思路来自 github.com/cpina/pepephone-data（MIT 许可，2020 年）。
struct PepephoneAPI: Sendable {
    private static let base = "https://\(AllowedServer.host)/v1"

    let transport: HTTPTransport

    static func loginRequest(_ credentials: Credentials) throws -> URLRequest {
        struct Body: Encodable {
            let email: String
            let password: String
            let source = "ECARE_WEB"
        }
        var request = URLRequest(url: URL(string: "\(base)/auth")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(Body(email: credentials.email, password: credentials.password))
        return request
    }

    static func consumptionRequest(phone: String, token: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "\(base)/consumption/\(phone)")!)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// 登录一次，返回 token。只发一个请求，失败不重试。
    func logIn(_ credentials: Credentials) async throws -> String {
        let json = try await exchange(Self.loginRequest(credentials), step: .login)
        let fields = FieldNames.collect(json)
        guard let token = json.object?["jwt"] else {
            throw FetchFailure(report: FetchReport(step: .login, cause: .unexpectedFields, statusCode: 200,
                                                   missingFields: ["jwt"], receivedFields: fields))
        }
        guard case .string(let text) = token, Self.looksLikeToken(text) else {
            throw FetchFailure(report: FetchReport(step: .login, cause: .unexpectedFields, statusCode: 200,
                                                   malformedFields: ["jwt"], receivedFields: fields))
        }
        return text
    }

    /// 查流量。成功时也带回字段名，方便核对接口。
    func consumption(phone: String, token: String, now: Date) async throws -> (UsageReading, FetchReport) {
        let json = try await exchange(Self.consumptionRequest(phone: phone, token: token), step: .consumption)
        return try Self.readConsumption(json, now: now)
    }

    static func readConsumption(_ json: JSONValue, now: Date) throws -> (UsageReading, FetchReport) {
        var missing = Set<String>()
        var malformed = Set<String>()
        let root = json.object ?? [:]

        func megabytes(_ value: JSONValue?, _ name: String) -> Double {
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

        var total = megabytes(root["dataFlat"], "dataFlat")
        // 没有 bundles 表示没有额外流量包，原项目也是这样处理的。
        if let bundles = root["bundles"], bundles != .null {
            if case .array(let items) = bundles {
                for item in items {
                    total += megabytes(item.object?["data"], "bundles[].data")
                }
            } else {
                malformed.insert("bundles")
            }
        }
        let used = megabytes(root["dataConsumeAll"], "dataConsumeAll")
            + megabytes(root["dataConsumeRoamingRlah"], "dataConsumeRoamingRlah")

        var report = FetchReport(step: .consumption, cause: .ok, statusCode: 200,
                                 missingFields: missing.sorted(), malformedFields: malformed.sorted(),
                                 receivedFields: FieldNames.collect(json))
        guard missing.isEmpty, malformed.isEmpty else {
            report.cause = .unexpectedFields
            throw FetchFailure(report: report)
        }
        return (UsageReading(totalMB: total, usedMB: used, takenAt: now), report)
    }

    private static func looksLikeToken(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { $0.value > 32 && $0.value < 127 }
    }

    private func exchange(_ request: URLRequest, step: FetchReport.Step) async throws -> JSONValue {
        let reply: HTTPReply
        do {
            reply = try await transport.send(request)
        } catch TransportError.notSent(let code) {
            throw FetchFailure(report: FetchReport(step: step, cause: .offline, systemCode: code))
        } catch TransportError.unknownOutcome(let code) {
            throw FetchFailure(report: FetchReport(step: step, cause: .noResponse, systemCode: code))
        } catch {
            throw FetchFailure(report: FetchReport(step: step, cause: .noResponse))
        }

        let json = JSONValue.parse(reply.body)
        let fields = json.map(FieldNames.collect) ?? []
        switch reply.statusCode {
        case 200...299:
            guard let json, json.object != nil else {
                throw FetchFailure(report: FetchReport(step: step, cause: .notJSON, statusCode: reply.statusCode))
            }
            return json
        case 300...399:
            throw FetchFailure(report: FetchReport(step: step, cause: .redirected, statusCode: reply.statusCode,
                                                   receivedFields: fields))
        case 403 where json?.object == nil:
            throw FetchFailure(report: FetchReport(step: step, cause: .blocked, statusCode: 403))
        default:
            throw FetchFailure(report: FetchReport(step: step, cause: .badStatus, statusCode: reply.statusCode,
                                                   receivedFields: fields))
        }
    }
}

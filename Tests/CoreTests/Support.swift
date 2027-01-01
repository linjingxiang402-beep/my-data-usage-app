import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MyDataUsageCore

let calendar = BillingCalendar()
let madrid = TimeZone(identifier: "Europe/Madrid")!

func at(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, year: Int = 2026) -> Date {
    calendar.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

/// 明显是编出来的账号，只用于测试。
let someone = Credentials(email: "test@example.com", password: "not-a-real-password", phone: "600000000")

final class MemoryVault: CredentialVault, @unchecked Sendable {
    var credentials: Credentials?
    var session: LoginSession?
    var device: String?
    var error: VaultError?

    init(_ credentials: Credentials? = nil, token: String? = nil) {
        self.credentials = credentials
        session = token.map { LoginSession(access: $0, refresh: "long-\($0)") }
    }

    func loadCredentials() throws -> Credentials? { if let error { throw error }; return credentials }
    func saveCredentials(_ credentials: Credentials) throws { if let error { throw error }; self.credentials = credentials }
    func loadSession() throws -> LoginSession? { if let error { throw error }; return session }
    func saveSession(_ session: LoginSession?) throws { if let error { throw error }; self.session = session }
    func deviceID() throws -> String {
        if let error { throw error }
        let id = device ?? UUID().uuidString
        device = id
        return id
    }
    func clear() throws { if let error { throw error }; credentials = nil; session = nil; device = nil }
}

/// 假服务器：按顺序给出准备好的回应，并记下收到的请求。
final class FakeServer: HTTPTransport, @unchecked Sendable {
    enum Answer {
        case reply(Int, String)
        case fail(TransportError)
    }

    private let lock = NSLock()
    private var answers: [Answer]
    private var received: [URLRequest] = []
    var onRequest: (@Sendable (URLRequest) -> Void)?
    var delay: UInt64 = 0

    init(_ answers: [Answer]) { self.answers = answers }

    var requests: [URLRequest] { lock.withLock { received } }
    var paths: [String] { requests.map { $0.url!.path } }
    var logins: Int { paths.filter { $0 == "/v1/auth" }.count }
    var renewals: Int { paths.filter { $0 == "/v1/auth/refresh" }.count }
    var reads: Int { paths.filter { $0.hasPrefix("/v1/consumption/") }.count }
    var codesSent: Int { paths.filter { $0.hasPrefix("/v1/otp/sms/") || $0.hasPrefix("/v1/otp/email/") }.count }

    func add(_ more: [Answer]) { lock.withLock { answers += more } }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        let answer: Answer = lock.withLock {
            received.append(request)
            return answers.isEmpty ? .fail(.unknownOutcome(code: -1)) : answers.removeFirst()
        }
        onRequest?(request)
        if delay > 0 { try await Task.sleep(nanoseconds: delay) }
        switch answer {
        case .reply(let status, let body): return HTTPReply(statusCode: status, body: Data(body.utf8))
        case .fail(let error): throw error
        }
    }
}

let loginOK = FakeServer.Answer.reply(200, #"{"accessToken":"aaa.bbb.ccc","refreshToken":"long.one"}"#)
let renewOK = FakeServer.Answer.reply(200, #"{"accessToken":"new.access","refreshToken":"new.long"}"#)
let refused = FakeServer.Answer.reply(401, #"{"error":{"code":10401,"message":"x"}}"#)
/// 和真机上看到的回应一样的字段。
let codeNeeded = FakeServer.Answer.reply(400, #"""
{"uuid":"u","error":{"code":10078,"message":"x","description":null},"accessToken":"temporary","scope":"login","notifiers":[]}
"""#)
let wrongCode = FakeServer.Answer.reply(400, #"{"uuid":"u","error":{"code":10079,"message":"x","description":null}}"#)
let wrongPassword = FakeServer.Answer.reply(400, #"""
{"uuid":"u","error":{"code":20004,"message":"Bad credentials","description":null},"accessToken":null,"scope":null,"notifiers":null}
"""#)
func usageOK(usedMB: Double = 2048) -> FakeServer.Answer {
    .reply(200, #"{"dataFlat":51200,"bundles":[{"data":51200}],"dataConsumeAll":\#(usedMB),"dataConsumeRoamingRlah":0}"#)
}

/// 模拟读写都失败的存储。
struct BrokenStorage: SharedStorage {
    func read(_ name: String) throws -> Data? { throw VaultError(code: -34018) }
    func write(_ data: Data, name: String) throws { throw VaultError(code: -34018) }
    func delete(_ name: String) throws { throw VaultError(code: -34018) }
}

extension SharedStore {
    var folder: URL { (storage as! FolderStorage).directory }
}

func temporaryStore() -> SharedStore {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return SharedStore(storage: FolderStorage(directory: url))
}

final class Clock: @unchecked Sendable {
    var date: Date
    init(_ date: Date) { self.date = date }
}

/// 做一个只有过期时间的假凭证。
func jwt(expiringAt date: Date) -> String {
    let payload = Data(#"{"exp":\#(Int(date.timeIntervalSince1970))}"#.utf8).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
    return "head.\(payload).tail"
}

func reading(_ usedMB: Double, _ date: Date) -> UsageReading {
    UsageReading(totalMB: 102400, usedMB: usedMB, takenAt: date)
}

func history(_ readings: [(Double, Date)]) -> UsageHistory {
    var history = UsageHistory()
    for (used, date) in readings { history.record(reading(used, date), calendar: calendar) }
    return history
}

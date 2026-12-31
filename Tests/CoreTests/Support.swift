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
    var token: String?
    var error: VaultError?

    init(_ credentials: Credentials? = nil, token: String? = nil) {
        self.credentials = credentials
        self.token = token
    }

    func loadCredentials() throws -> Credentials? { if let error { throw error }; return credentials }
    func saveCredentials(_ credentials: Credentials) throws { if let error { throw error }; self.credentials = credentials }
    func loadToken() throws -> String? { if let error { throw error }; return token }
    func saveToken(_ token: String?) throws { if let error { throw error }; self.token = token }
    func clear() throws { if let error { throw error }; credentials = nil; token = nil }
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
    var logins: Int { requests.filter { $0.httpMethod == "POST" }.count }
    var reads: Int { requests.filter { $0.httpMethod == "GET" }.count }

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

let loginOK = FakeServer.Answer.reply(200, #"{"jwt":"aaa.bbb.ccc"}"#)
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

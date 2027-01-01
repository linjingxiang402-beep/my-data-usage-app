import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct HTTPReply: Equatable, Sendable {
    let statusCode: Int
    let body: Data
}

enum TransportError: Error, Equatable {
    /// 确定请求没有到达服务器。
    case notSent(code: Int)
    /// 请求可能已经到达服务器，结果不清楚。
    case unknownOutcome(code: Int)
    /// 地址不是允许的那个，直接拒绝发送。
    case forbiddenAddress
}

protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPReply
}

/// 允许联系的服务器。账号、密码和 token 只会交给 Pepephone。
enum AllowedServer {
    static let host = "services.pepephone.com"
    /// 只查天气，只告诉它大概的位置。
    static let weather = "api.open-meteo.com"

    static func permits(_ url: URL?, host: String = AllowedServer.host) -> Bool {
        guard let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return parts.scheme == "https" && parts.host == host && parts.port == nil
            && parts.user == nil && parts.password == nil
    }
}

final class URLSessionTransport: HTTPTransport {
    private let session: URLSession
    private let host: String

    /// 每个实例只能联系一个服务器，查天气的碰不到 Pepephone，查流量的也碰不到别人。
    init(host: String = AllowedServer.host) {
        self.host = host
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        session = URLSession(configuration: configuration, delegate: RedirectBlocker(), delegateQueue: nil)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        guard AllowedServer.permits(request.url, host: host) else { throw TransportError.forbiddenAddress }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw TransportError.unknownOutcome(code: URLError.Code.badServerResponse.rawValue)
            }
            return HTTPReply(statusCode: http.statusCode, body: data)
        } catch let error as TransportError {
            throw error
        } catch {
            throw Self.classify(error)
        }
    }

    /// 这些错误发生在连上服务器之前，账号密码肯定没有发出去。
    private static let notSentCodes: Set<Int> = Set([
        URLError.Code.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
        .dataNotAllowed, .internationalRoamingOff, .callIsActive, .secureConnectionFailed,
        .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
        .serverCertificateHasUnknownRoot, .appTransportSecurityRequiresSecureConnection,
    ].map(\.rawValue))

    static func classify(_ error: Error) -> TransportError {
        let code = (error as? URLError)?.code.rawValue ?? (error as NSError).code
        return notSentCodes.contains(code) ? .notSent(code: code) : .unknownOutcome(code: code)
    }
}

/// 一律不跟随跳转，这样密码和 token 不会被带到别的网站。
final class RedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

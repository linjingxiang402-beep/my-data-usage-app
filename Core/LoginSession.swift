import Foundation

/// 打印出来是空的，免得不小心写进日志。
protocol Secret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

extension Secret {
    var description: String { "\(Self.self)(已隐藏)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// 登录成功后服务器给的凭证。只存在钥匙串里。
struct LoginSession: Codable, Equatable, Sendable, Secret {
    /// 查流量时带上，很快会过期。
    var access: String
    /// 用来换新的 access，这样不用每次都重新登录。
    var refresh: String?

    /// 快过期了，应该先续期再用。看不出什么时候过期时返回 false，等服务器拒绝了再续。
    func isExpiring(at now: Date) -> Bool {
        guard let expiry = Self.expiry(of: access) else { return false }
        return expiry.timeIntervalSince(now) < 60
    }

    /// 凭证中间那一段是公开格式（JWT），里面写着过期时间。
    static func expiry(of token: String) -> Date? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64),
              case .number(let seconds)? = JSONValue.parse(data)?.object?["exp"] else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}

/// 服务器要验证码时给的临时凭证。只放在内存里，不保存。
struct CodeChallenge: Equatable, Sendable, Secret {
    let token: String
    let scope: String
}

/// 验证码可以发到哪里。
struct CodeDestination: Equatable, Sendable, Identifiable {
    enum Kind: String, Sendable {
        case sms, email
    }

    let kind: Kind
    /// 服务器给的编号，要验证码时原样带回去。
    let reference: String
    /// 手机号最后 3 位。整个号码不留，也不显示。
    let tail: String?

    var id: String { "\(kind.rawValue)/\(reference)" }

    var title: String {
        switch kind {
        case .sms: return tail.map { "短信（尾号 \($0)）" } ?? "短信"
        case .email: return "邮箱"
        }
    }

    init(kind: Kind, reference: String, tail: String? = nil) {
        self.kind = kind
        self.reference = reference
        self.tail = tail
    }

    init?(_ json: JSONValue) {
        guard case .string(let type)? = json.object?["type"], let kind = Kind(rawValue: type.lowercased()) else {
            return nil
        }
        let reference: String
        switch json.object?["id"] {
        case .string(let text)?: reference = text
        case .number(let number)?: reference = Int(exactly: number).map(String.init) ?? ""
        default: reference = ""
        }
        var tail: String?
        if kind == .sms, case .string(let number)? = json.object?["to"] {
            let end = number.suffix(3)
            if end.count == 3, end.allSatisfy({ $0.isASCII && $0.isNumber }) { tail = String(end) }
        }
        self.init(kind: kind, reference: reference, tail: tail)
    }
}

/// 用户填的 6 位验证码。
struct CodeAnswer: Equatable, Sendable, Secret {
    let code: String
    let scope: String

    init?(_ code: String, for challenge: CodeChallenge) {
        guard code.count == 6, code.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        self.code = code
        scope = challenge.scope
    }
}

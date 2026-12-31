import Foundation

/// 登录要用的三样东西。只存在钥匙串里。
/// 故意让打印出来的内容是空的，免得不小心写进日志。
struct Credentials: Codable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var email: String
    var password: String
    var phone: String

    var description: String { "Credentials(已隐藏)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }

    enum InputProblem: Equatable {
        case email, password, phone

        var message: String {
            switch self {
            case .email: return "邮箱好像不对，请检查一下。"
            case .password: return "请输入密码。"
            case .phone: return "手机号要填 9 位数字，不用加 +34。"
            }
        }
    }

    /// 整理用户输入：去掉邮箱两边的空格，手机号去掉空格和 +34。密码原样保留。
    static func normalized(email: String, password: String, phone: String) -> Result<Credentials, InputError> {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."),
              !email.contains(where: \.isWhitespace) else {
            return .failure(InputError(problem: .email))
        }
        guard !password.isEmpty else { return .failure(InputError(problem: .password)) }
        guard let phone = normalizedPhone(phone) else { return .failure(InputError(problem: .phone)) }
        return .success(Credentials(email: email, password: password, phone: phone))
    }

    static func normalizedPhone(_ raw: String) -> String? {
        let ignored: Set<Character> = [" ", "-", ".", "(", ")", "\u{00A0}", "\t", "\n"]
        var text = String(raw.filter { !ignored.contains($0) })
        if text.hasPrefix("+34") {
            text.removeFirst(3)
        } else if text.hasPrefix("0034") {
            text.removeFirst(4)
        } else if text.hasPrefix("34"), text.count == 11 {
            text.removeFirst(2)
        }
        let digits: Set<Character> = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
        guard text.count == 9, text.allSatisfy(digits.contains) else { return nil }
        return text
    }

    struct InputError: Error, Equatable {
        let problem: InputProblem
    }
}

/// 存账号的地方。真机上是钥匙串，测试里是内存。
protocol CredentialVault: Sendable {
    func loadCredentials() throws -> Credentials?
    func saveCredentials(_ credentials: Credentials) throws
    func loadToken() throws -> String?
    func saveToken(_ token: String?) throws
    func clear() throws
}

struct VaultError: Error, Equatable {
    /// 系统给的钥匙串错误编号，例如 -34018。
    let code: Int
}

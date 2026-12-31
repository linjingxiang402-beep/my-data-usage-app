import Foundation

/// 「查看出错原因」页面用的全部内容。
/// 只有步骤、状态码和字段名，没有地方可以放邮箱、手机号、密码或 token。
struct FetchReport: Codable, Equatable, Sendable {
    enum Step: String, Codable, Sendable {
        case account, renew, login, code, consumption, save

        var title: String {
            switch self {
            case .account: return "第 1 步：读取手机里保存的账号"
            case .renew: return "第 2 步：延长上次的登录"
            case .login: return "第 2 步：登录 Pepephone"
            case .code: return "第 2 步：验证码"
            case .consumption: return "第 3 步：查询流量"
            case .save: return "第 4 步：保存结果"
            }
        }
    }

    enum Cause: String, Codable, Sendable {
        case ok
        case offline
        case noResponse
        case badStatus
        /// 403，而且回的是网页不是数据：请求在到达 Pepephone 的程序之前就被防护系统挡住了。
        case blocked
        case redirected
        case notJSON
        case unexpectedFields
        case tokenRejected
        /// 服务器要短信或邮箱验证码。
        case codeRequired
        case wrongCode
        case codeTooOften
        case codeUnavailable
        case loginStopped
        case loginInProgress
        case deviceStorage

        var explanation: String {
            switch self {
            case .ok: return "读取成功，没有出错。"
            case .offline: return "手机没有连上网，请求没有发出去。"
            case .noResponse: return "请求发出去了，但没有收到完整的回应。"
            case .badStatus: return "服务器拒绝了请求，看下面的状态码。"
            case .blocked: return "请求被服务器前面的防护系统挡住了，不代表密码有错。"
            case .redirected: return "服务器想把请求转到别的地址。为了保护密码，App 没有跟过去。"
            case .notJSON: return "服务器有回应，但内容不是 App 认识的格式。接口可能已经变了。"
            case .unexpectedFields: return "服务器有回应，但字段和以前不一样。接口可能已经变了。"
            case .tokenRejected: return "登录成功了，但查流量时服务器不认这次登录。可能是手机号不对，也可能是接口变了。"
            case .codeRequired: return "Pepephone 要验证码才能登录。请在 App 里重新登录，收到验证码后填进去。"
            case .wrongCode: return "验证码不对，或者已经过期。"
            case .codeTooOften: return "刚才已经要过验证码了，过几分钟再试。"
            case .codeUnavailable: return "现在不能用这个方式收验证码，换一个方式或者晚点再试。"
            case .loginStopped: return "之前登录没有成功，所以 App 停止了自动登录，免得账号被锁。"
            case .loginInProgress: return "另一次登录还没结束，过一分钟再试。"
            case .deviceStorage: return "手机里的存储读写失败，和 Pepephone 无关。可能是安装时的签名有问题。"
            }
        }
    }

    var step: Step
    var cause: Cause
    var statusCode: Int?
    /// 没有状态码时，系统给的错误编号。
    var systemCode: Int?
    /// Pepephone 自己的错误编号（回应里的 error.code）。只收短数字，放不下手机号。
    var serverCode: Int?
    var missingFields: [String] = []
    var malformedFields: [String] = []
    var receivedFields: [String] = []

    var isSuccess: Bool { cause == .ok }

    /// 官网登录页把这几个编号显示成「邮箱或密码不对」。
    var isWrongPassword: Bool { serverCode.map((20001...20004).contains) ?? false }

    var statusText: String {
        if let statusCode { return String(statusCode) }
        if let systemCode { return "没有（系统错误编号 \(systemCode)）" }
        return "没有"
    }
}

struct FetchFailure: Error, Equatable {
    let report: FetchReport
}

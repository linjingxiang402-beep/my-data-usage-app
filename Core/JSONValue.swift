import Foundation

/// 通用 JSON。接口没有官方文档，先原样解析，再逐个字段检查，
/// 这样字段变了能说清楚是哪一个。
enum JSONValue: Decodable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    static func parse(_ data: Data) -> JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: data)
    }

    var object: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }
}

/// 从 JSON 里只取字段名，绝不取值。
enum FieldNames {
    static let hidden = "(已隐藏)"
    private static let limit = 60

    static func collect(_ json: JSONValue) -> [String] {
        var names = Set<String>()
        walk(json, path: "", depth: 0, into: &names)
        return Array(names.sorted().prefix(limit))
    }

    private static func walk(_ json: JSONValue, path: String, depth: Int, into names: inout Set<String>) {
        guard depth < 4 else { return }
        switch json {
        case .object(let members):
            for (key, value) in members {
                let safe = sanitize(key)
                let full = path.isEmpty ? safe : "\(path).\(safe)"
                names.insert(full)
                walk(value, path: full, depth: depth + 1, into: &names)
            }
        case .array(let items):
            for item in items {
                walk(item, path: "\(path)[]", depth: depth + 1, into: &names)
            }
        default:
            break
        }
    }

    /// 有的接口会拿手机号或邮箱当字段名，所以只放行看起来像程序字段名的文字。
    static func sanitize(_ key: String) -> String {
        guard (1...40).contains(key.count), let first = key.unicodeScalars.first else { return hidden }
        let letters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let digits = CharacterSet(charactersIn: "0123456789")
        let allowed = letters.union(digits).union(CharacterSet(charactersIn: "_-"))
        guard letters.contains(first) || first == "_" else { return hidden }
        guard key.unicodeScalars.allSatisfy(allowed.contains) else { return hidden }
        guard key.unicodeScalars.filter(digits.contains).count <= 3 else { return hidden }
        return key
    }
}

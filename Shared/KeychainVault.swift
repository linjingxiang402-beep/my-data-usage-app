import Foundation
import Security

/// 钥匙串的基本读写。
///
/// 没有指定 access group：系统会默认用签名里列的第一个共享组。
/// App 和小组件用同一份证书签名，第一个组相同，所以两边能读到同一份。
/// 用别的证书重新签名时组名会变，不写死名字才不会读不到。
struct KeychainStorage: SharedStorage {
    let service: String

    func read(_ name: String) throws -> Data? {
        var query = query(name)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return result as? Data
    }

    func write(_ data: Data, name: String) throws {
        let values: [String: Any] = [
            kSecValueData as String: data,
            // 锁屏时小组件也要能用；不会跟着备份搬到别的手机。
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query(name) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let new = query(name).merging(values) { _, value in value }
            try check(SecItemAdd(new as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    func delete(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func query(_ name: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name,
            // 不同步到 iCloud，只留在这台手机上。
            kSecAttrSynchronizable as String: false,
        ]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw VaultError(code: Int(status)) }
    }
}

/// 账号密码和 token 都只存在这里。
struct KeychainVault: CredentialVault {
    private enum Item: String, CaseIterable {
        case credentials, token
    }

    private let keychain: KeychainStorage

    init(service: String = "mydatausage") {
        keychain = KeychainStorage(service: service)
    }

    func loadCredentials() throws -> Credentials? {
        guard let data = try keychain.read(Item.credentials.rawValue) else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    func saveCredentials(_ credentials: Credentials) throws {
        try keychain.write(JSONEncoder().encode(credentials), name: Item.credentials.rawValue)
    }

    func loadToken() throws -> String? {
        try keychain.read(Item.token.rawValue).flatMap { String(data: $0, encoding: .utf8) }
    }

    func saveToken(_ token: String?) throws {
        if let token {
            try keychain.write(Data(token.utf8), name: Item.token.rawValue)
        } else {
            try keychain.delete(Item.token.rawValue)
        }
    }

    func clear() throws {
        for item in Item.allCases { try keychain.delete(item.rawValue) }
    }
}

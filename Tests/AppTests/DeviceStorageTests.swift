import Foundation
import Security
import Testing
@testable import MyDataUsage

/// 真正的钥匙串和 App Group，只能在苹果系统上测。
@Suite(.serialized)
struct DeviceStorageTests {
    private let vault = KeychainVault(service: "mydatausage-tests")
    private let someone = Credentials(email: "test@example.com", password: "not-a-real-password", phone: "600000000")

    @Test func 钥匙串能存能改能删() throws {
        try vault.clear()
        #expect(try vault.loadCredentials() == nil)
        try vault.saveCredentials(someone)
        #expect(try vault.loadCredentials() == someone)

        var changed = someone
        changed.password = "another"
        try vault.saveCredentials(changed)
        #expect(try vault.loadCredentials() == changed)

        let session = LoginSession(access: "abc", refresh: "def")
        try vault.saveSession(session)
        #expect(try vault.loadSession() == session)
        try vault.saveSession(nil)
        #expect(try vault.loadSession() == nil)

        let device = try vault.deviceID()
        #expect(try vault.deviceID() == device)

        try vault.clear()
        #expect(try vault.loadCredentials() == nil)
        #expect(try vault.deviceID() != device)
        try vault.clear()
        // 本来就没有时再删一次也不能报错。
        try vault.clear()
    }

    @Test func 账号存进了App和小组件共用的那一组() throws {
        try vault.saveCredentials(someone)
        defer { try? vault.clear() }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "mydatausage-tests",
            kSecReturnAttributes as String: true,
        ]
        var result: CFTypeRef?
        #expect(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        let attributes = try #require(result as? [String: Any])
        #expect((attributes[kSecAttrAccessGroup as String] as? String)?.hasSuffix(".shared") == true)
        #expect(attributes[kSecAttrAccessible as String] as? String
            == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func 能打开AppGroup共享文件夹() throws {
        #expect(AppEnvironment.appGroupID.hasPrefix("group."))
        #expect(AppEnvironment.sharedStorage() is FolderStorage)
    }

    @Test func 没有AppGroup时用钥匙串也能保存全部记录() throws {
        let store = SharedStore(storage: KeychainStorage(service: "mydatausage-tests-data"))
        try store.clear()
        defer { try? store.clear() }
        #expect(try store.loadUsage() == UsageData())

        var usage = UsageData()
        for day in 0..<60 {
            let reading = UsageReading(totalMB: 102400, usedMB: Double(day * 500),
                                       takenAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(day) * 86400))
            usage.reading = reading
            usage.history.record(reading, calendar: BillingCalendar())
        }
        try store.saveUsage(usage)
        #expect(try store.loadUsage() == usage)
        try store.saveGuard(LoginGuard(state: .needsPassword))
        #expect(try store.loadGuard().state == .needsPassword)
    }
}

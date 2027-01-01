import Foundation

/// 真机上实际使用的存储和联网组合。
enum AppEnvironment {
    /// 来自 Config/App.xcconfig，App 和小组件的 Info.plist 里各有一份，内容相同。
    static var appGroupID: String {
        Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? ""
    }

    static func makeService() -> RefreshService {
        RefreshService(
            vault: KeychainVault(),
            store: SharedStore(storage: sharedStorage()),
            api: PepephoneAPI(transport: URLSessionTransport())
        )
    }

    static func makeWeather() -> WeatherService {
        WeatherService(store: SharedStore(storage: sharedStorage()),
                       api: WeatherAPI(transport: URLSessionTransport(host: AllowedServer.weather)))
    }

    /// 优先用 App Group。买来的或免费的证书常常没有这个权限，
    /// 这时改用共享钥匙串，不然小组件拿不到数据。
    static func sharedStorage() -> SharedStorage {
        if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return FolderStorage(directory: folder)
        }
        return KeychainStorage(service: "mydatausage-data")
    }

    static func loadState(_ service: RefreshService, now: Date = Date()) -> SavedState {
        SavedState.load(vault: service.vault, store: service.store, now: now)
    }
}

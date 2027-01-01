import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 存在手机里的天气。不含账号，位置也只是大概的。
struct SkyData: Codable, Equatable, Sendable {
    /// 海面要不要跟着当地天气。nil 表示还没问过。
    var isOn: Bool?
    var place: Place?
    var weather: Weather?

    /// 关掉以后不留位置。
    mutating func turnOff() {
        isOn = false
        place = nil
        weather = nil
    }

    /// 这个时候的天空。没有位置时按西班牙的时间，天气不知道就画成晴天。
    func sky(at date: Date) -> SeaSky {
        SeaSky(at: date, place: place ?? .spain, weather: weather)
    }
}

/// 查天气。用的是免费的 Open-Meteo，不用注册，也没有密钥。
struct WeatherAPI: Sendable {
    struct Failure: Error, Equatable {}

    let transport: HTTPTransport

    func current(at place: Place, now: Date) async throws -> Weather {
        let reply = try await transport.send(Self.request(for: place))
        guard reply.statusCode == 200 else { throw Failure() }
        return try Self.read(reply.body, now: now)
    }

    static func request(for place: Place) -> URLRequest {
        var address = URLComponents()
        address.scheme = "https"
        address.host = AllowedServer.weather
        address.path = "/v1/forecast"
        address.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.1f", place.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.1f", place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,cloud_cover,wind_speed_10m"),
        ]
        var request = URLRequest(url: address.url!)
        // 系统默认会写上 App 的名字和手机语言，查天气用不着，换成通用的。
        request.setValue("weather", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }

    static func read(_ body: Data, now: Date) throws -> Weather {
        struct Answer: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let weather_code: Double
                let cloud_cover: Double
                let wind_speed_10m: Double
            }
            let current: Current
        }
        guard let current = try? JSONDecoder().decode(Answer.self, from: body).current,
              (0...99).contains(current.weather_code), abs(current.temperature_2m) < 80 else { throw Failure() }
        return Weather(code: Int(current.weather_code), temperature: current.temperature_2m,
                       cloudCover: current.cloud_cover, wind: current.wind_speed_10m, takenAt: now)
    }
}

/// 需要时才去查天气，查不到就先用上次的。
struct WeatherService: Sendable {
    /// 天气大约一刻钟更新一次，查得再勤也一样。
    static let minimumInterval: TimeInterval = 20 * 60

    let store: SharedStore
    let api: WeatherAPI
    var now: @Sendable () -> Date = { Date() }

    /// place 是刚刚定位到的地方，没有就用上次的。返回最新的天气。
    @discardableResult
    func update(place: Place? = nil) async -> SkyData {
        var sky = (try? store.loadSky()) ?? SkyData()
        guard sky.isOn == true, let place = place ?? sky.place else { return sky }
        if sky.place == place, let last = sky.weather?.takenAt {
            let age = now().timeIntervalSince(last)
            if age >= 0, age < Self.minimumInterval { return sky }
        }
        let weather = try? await api.current(at: place, now: now())
        try? store.changeSky {
            // 等回应的时候用户可能关掉了开关，或者清除了记录。
            guard $0.isOn == true else { return }
            // 换了地方，旧地方的天气不能再用。
            if $0.place != place { $0.weather = nil }
            $0.place = place
            if let weather { $0.weather = weather }
        }
        sky = (try? store.loadSky()) ?? sky
        return sky
    }
}

import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MyDataUsageCore

private final class MemoryStorage: SharedStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    func read(_ name: String) throws -> Data? { lock.withLock { items[name] } }
    func write(_ data: Data, name: String) throws { lock.withLock { items[name] = data } }
    func delete(_ name: String) throws { lock.withLock { items[name] = nil } }
}

private func weather(_ code: Int, cloud: Double = 100, wind: Double = 10, at date: Date = at(1, 14, 13)) -> Weather {
    Weather(code: code, temperature: 12.4, cloudCover: cloud, wind: wind, takenAt: date)
}

private let berlin = Place(latitude: 52.52, longitude: 13.41)!

/// 文档里的格式。
private func answer(_ code: Int, temperature: Double = 12.4) -> FakeServer.Answer {
    .reply(200, """
    {"latitude":52.52,"longitude":13.419998,"utc_offset_seconds":0,"timezone":"GMT",
     "current_units":{"time":"iso8601","temperature_2m":"°C"},
     "current":{"time":"2027-01-14T12:00","interval":900,"temperature_2m":\(temperature),
                "weather_code":\(code),"cloud_cover":100,"wind_speed_10m":18.4}}
    """)
}

@Suite struct SunTests {
    @Test func 位置只留一位小数_乱写的不要() {
        #expect(Place(latitude: 52.5200066, longitude: 13.404954) == Place(latitude: 52.5, longitude: 13.4))
        #expect(Place(latitude: 91, longitude: 0) == nil)
        #expect(Place(latitude: .nan, longitude: 0) == nil)
    }

    @Test func 太阳高低和真的一样() {
        func height(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Double {
            SunPosition(at: at(month, day, hour, minute, year: 2027), place: .spain).elevation
        }
        // 马德里 1 月 14 日：8:36 日出，18:10 日落，中午最高约 28 度。6 月中午约 73 度。
        #expect(abs(height(1, 14, 8, 36)) < 1.5)
        #expect(abs(height(1, 14, 18, 10)) < 1.5)
        #expect(abs(height(1, 14, 13, 24) - 28.3) < 0.7)
        #expect(abs(height(6, 21, 14, 15) - 73) < 0.7)
        #expect(height(1, 14, 23, 0) < -40)
    }

    @Test func 早上太阳在左边_傍晚在右边_南半球反过来() {
        let morning = at(3, 20, 9), evening = at(3, 20, 18)
        #expect(SeaSky(at: morning, place: .spain, weather: nil).sunX < -0.2)
        #expect(SeaSky(at: evening, place: .spain, weather: nil).sunX > 0.2)
        let south = Place(latitude: -33.9, longitude: -3.7)!
        #expect(SeaSky(at: morning, place: south, weather: nil).sunX > 0.2)
    }

    @Test func 一天里天会黑会亮() {
        func sky(_ hour: Int, _ minute: Int = 0) -> SeaSky { SeaSky(at: at(1, 14, hour, minute), place: .spain, weather: nil) }
        #expect(sky(13).night == 0 && sky(13).dusk < 0.05 && sky(13).shine == 1)
        #expect(sky(18).dusk > 0.9 && sky(18).night < 0.1 && sky(18).pictureName == "SeaDusk")
        #expect(sky(23).night == 1 && sky(23).shine == 1 && sky(23).isDark && sky(23).pictureName == "SeaNight")
        #expect(!sky(13).isDark && sky(13).pictureName == "SeaDay")
        // 每隔一分钟看一次，不会突然跳一下。太阳换成月亮的那一刻，两个都不亮。
        var last = sky(0)
        for minute in 1..<1440 {
            let now = sky(minute / 60, minute % 60)
            #expect(abs(now.night - last.night) < 0.06 && abs(now.dusk - last.dusk) < 0.06 && abs(now.shine - last.shine) < 0.1)
            if abs(now.sunX - last.sunX) > 0.05 { #expect(now.shine < 0.02 && last.shine < 0.02) }
            last = now
        }
    }
}

@Suite struct WeatherTests {
    private let noon = at(1, 14, 13)

    private func sky(_ weather: Weather?) -> SeaSky { SeaSky(at: noon, place: .spain, weather: weather) }

    @Test func 当地下什么_海上就下什么() {
        #expect(sky(weather(0, cloud: 0)).rain == 0)
        #expect(sky(weather(63)).rain > 0.5 && sky(weather(63)).snow == 0)
        #expect(sky(weather(65)).rain > sky(weather(61)).rain)
        #expect(sky(weather(75)).snow == 1 && sky(weather(75)).rain == 0)
        #expect(sky(weather(45)).fog == 1)
        #expect(!sky(weather(63)).isDark)
        #expect(sky(weather(95)).storm == 1 && sky(weather(95)).rain > 0.9 && sky(weather(95)).isDark)
        #expect(sky(weather(3)).cloud >= 0.85 && sky(weather(3)).pictureName == "SeaDayCloudy")
        #expect(sky(weather(2, cloud: 50)).cloud < 0.7)
        #expect(sky(weather(63)).pictureName == "SeaDayRain" && sky(weather(71)).pictureName == "SeaDaySnow")
    }

    @Test func 风越大浪越大_但有上限() {
        #expect(sky(weather(0, wind: 40)).waves > sky(weather(0, wind: 5)).waves)
        #expect(sky(weather(0, wind: 300)).waves == 1.5)
        #expect(sky(weather(95, wind: 0)).waves >= 1.35)
    }

    @Test func 太旧的天气不算数() {
        let old = weather(95, at: noon.addingTimeInterval(-4 * 3600))
        #expect(sky(old) == sky(nil))
        #expect(!old.isUseful(at: noon))
    }

    @Test func 每个编号都有说法和图() {
        for code in 0...99 {
            let one = weather(code)
            #expect(!one.title.isEmpty && !one.icon(isNight: true).isEmpty)
            #expect((0...1).contains(one.strength))
            #expect((one.strength > 0) == [.drizzle, .rain, .snow, .storm].contains(one.kind), "\(code)")
        }
        #expect(weather(61).line == "小雨 · 12°")
    }

    @Test func 天气慢慢变过去() {
        let clear = sky(nil), storm = sky(weather(95))
        let half = clear.moved(toward: storm, by: 0.5)
        #expect(half.rain > clear.rain && half.rain < storm.rain)
        var now = clear
        for _ in 0..<600 { now = now.moved(toward: storm, by: 0.026) }
        #expect(now == storm)
    }

    @Test func 闪电隔几秒才一次_天晴就停() {
        var lightning = Lightning(), strikes: [Double] = [], last = 0
        for frame in 0..<(120 * 120) {
            lightning.step(1 / 120, storm: 1)
            if lightning.count != last { strikes.append(Double(frame) / 120); last = lightning.count }
            #expect((0...1).contains(lightning.flash))
        }
        #expect(strikes.count > 6)
        #expect(zip(strikes, strikes.dropFirst()).allSatisfy { $1 - $0 >= Lightning.shortestWait - 0.02 })
        #expect(Set(zip(strikes, strikes.dropFirst()).map { Int(($1 - $0) * 10) }).count > 3)
        for _ in 0..<1200 { lightning.step(1 / 120, storm: 0) }
        #expect(lightning.flash == 0 && lightning.count == last)
    }
}

@Suite struct WeatherServiceTests {
    private let noon = at(1, 14, 13)

    private func make(_ answers: [FakeServer.Answer], now: Date? = nil) -> (WeatherService, FakeServer) {
        let server = FakeServer(answers), time = now ?? noon
        return (WeatherService(store: SharedStore(storage: MemoryStorage()), api: WeatherAPI(transport: server), now: { time }), server)
    }

    @Test func 只告诉天气服务大概的位置() throws {
        let request = WeatherAPI.request(for: Place(latitude: 52.5200066, longitude: 13.404954)!)
        let url = try #require(request.url?.absoluteString)
        #expect(url.hasPrefix("https://api.open-meteo.com/v1/forecast?latitude=52.5&longitude=13.4&current="))
        #expect(request.httpBody == nil && request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "weather")
        // 查天气的不能联系 Pepephone，查流量的不能联系天气服务。
        #expect(AllowedServer.permits(request.url, host: AllowedServer.weather))
        #expect(!AllowedServer.permits(request.url))
        #expect(!AllowedServer.permits(URL(string: "https://services.pepephone.com/v1/auth"), host: AllowedServer.weather))
    }

    @Test func 没打开时不查() async {
        let (service, server) = make([answer(63)])
        await service.update(place: berlin)
        #expect(server.requests.isEmpty)
        try? service.store.changeSky { $0.isOn = true }
        await service.update()
        #expect(server.requests.isEmpty, "不知道在哪里，也不查")
        let sky = await service.update(place: berlin)
        #expect(server.requests.count == 1 && sky.weather?.code == 63 && sky.place == berlin)
    }

    @Test func 刚查过就不再查_换了地方要再查() async {
        let (service, server) = make([answer(63), answer(0)])
        try? service.store.changeSky { $0.isOn = true }
        await service.update(place: berlin)
        await service.update(place: berlin)
        await service.update()
        #expect(server.requests.count == 1)
        let sky = await service.update(place: .spain)
        #expect(server.requests.count == 2 && sky.weather?.code == 0)
    }

    @Test func 查不到就用上次的_但不用别处的() async {
        let bad: [FakeServer.Answer] = [.reply(500, ""), .reply(200, "{}"), .reply(200, "<html>"), answer(7777), .fail(.notSent(code: -1009))]
        let (first, _) = make([answer(63)])
        try? first.store.changeSky { $0.isOn = true }
        await first.update(place: berlin)
        for one in bad {
            let later = noon.addingTimeInterval(3600)
            let service = WeatherService(store: first.store, api: WeatherAPI(transport: FakeServer([one])), now: { later })
            #expect(await service.update().weather?.code == 63)
        }
        let moved = WeatherService(store: first.store, api: WeatherAPI(transport: FakeServer([.reply(500, "")])), now: { at(1, 14, 14) })
        let sky = await moved.update(place: .spain)
        #expect(sky.weather == nil && sky.place == .spain)
    }

    @Test func 查的时候关掉了_结果不要() async throws {
        let (service, server) = make([answer(63)])
        try service.store.changeSky { $0.isOn = true }
        server.onRequest = { _ in try? service.store.changeSky { $0.turnOff() } }
        let sky = await service.update(place: berlin)
        #expect(sky == SkyData(isOn: false))
    }

    @Test func 清除记录时也清掉位置_但记得开关() throws {
        for isOn in [true, false] {
            let (service, _) = make([])
            try service.store.changeSky { $0 = SkyData(isOn: isOn, place: berlin, weather: weather(0)) }
            try service.store.clear()
            #expect(try service.store.loadSky() == SkyData(isOn: isOn))
        }
        let (service, _) = make([])
        try service.store.clear()
        #expect(try service.store.loadSky() == SkyData())
    }

    /// 打包时从真的天气服务拿一份回来，看格式有没有变。只查柏林，和用户在哪里无关。
    @Test func 真的天气服务的格式没有变() throws {
        guard let path = ProcessInfo.processInfo.environment["REAL_WEATHER"] else { return }
        let real = try WeatherAPI.read(Data(contentsOf: URL(fileURLWithPath: path)), now: noon)
        #expect((0...100).contains(real.cloudCover) && real.wind >= 0)
    }
}

@Suite struct IslandTests {
    private func content(usedMB: Double, totalMB: Double = 197.33 * 1024) throws -> IslandContent {
        var usage = UsageData()
        let reading = UsageReading(totalMB: totalMB, usedMB: usedMB, takenAt: at(1, 14, 13))
        usage.reading = reading
        usage.history.record(reading, calendar: calendar)
        let summary = try #require(UsageSummary(usage: usage, lastFetchFailed: false, now: at(1, 14, 13, 5), clock: madrid))
        return IslandContent(summary, sky: SeaSky())
    }

    @Test func 灵动岛上写什么() throws {
        let one = try content(usedMB: 564)
        #expect(one.number == "196.8" && one.compact == "196.8G" && one.total == "197.3 GB")
        #expect(one.daysUntilReset == 18 && !one.isLow && one.freshness == "13:00 更新")
        #expect(try content(usedMB: 197 * 1024).isLow)
        // 系统规定内容不能超过 4 KB。
        #expect(try JSONEncoder().encode(one).count < 1000)
    }

    @Test func 显示了一半时间就重新开始() {
        let start = at(1, 14, 8)
        #expect(!IslandClock.shouldRestart(startedAt: start, now: start.addingTimeInterval(3 * 3600)))
        #expect(IslandClock.shouldRestart(startedAt: start, now: start.addingTimeInterval(5 * 3600)))
        #expect(IslandClock.shouldRestart(startedAt: start, now: start.addingTimeInterval(-60)))
    }
}

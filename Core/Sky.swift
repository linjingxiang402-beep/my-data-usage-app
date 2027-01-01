import Foundation

/// 大概的位置，只留一位小数，误差有几公里。查天气和算日出日落够用了。
struct Place: Codable, Equatable, Sendable {
    let latitude: Double
    let longitude: Double

    init?(latitude: Double, longitude: Double) {
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        self.latitude = (latitude * 10).rounded() / 10
        self.longitude = (longitude * 10).rounded() / 10
    }

    /// 没有定位时按西班牙中部算日出日落。
    static let spain = Place(latitude: 40.4, longitude: -3.7)!
}

/// 太阳现在在天上哪里。
struct SunPosition: Equatable, Sendable {
    /// 比海平线高多少度，负数是已经落下去了。
    let elevation: Double
    /// 偏东还是偏西：正东是 1，正西是 -1。
    let eastward: Double

    /// 天文历书里的简化算法，误差不到半度。
    init(at date: Date, place: Place) {
        let days = (date.timeIntervalSince1970 - 946_728_000) / 86_400
        func radians(_ degrees: Double) -> Double { degrees.truncatingRemainder(dividingBy: 360) * .pi / 180 }
        let anomaly = radians(357.529 + 0.98560028 * days)
        let longitude = radians(280.459 + 0.98564736 * days) + (1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * .pi / 180
        let tilt = radians(23.439 - 0.00000036 * days)
        let ascension = atan2(cos(tilt) * sin(longitude), cos(longitude))
        let declination = asin(sin(tilt) * sin(longitude))
        let hour = radians(280.46061837 + 360.98564736629 * days + place.longitude) - ascension
        let latitude = place.latitude * .pi / 180
        let height = asin(sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hour))
        elevation = height * 180 / .pi
        eastward = -cos(declination) * sin(hour) / max(cos(height), 0.001)
    }
}

/// 一个地方现在的天气。
struct Weather: Codable, Equatable, Sendable {
    /// 世界气象组织的天气编号，例如 0 是晴，63 是中雨，95 是雷雨。
    let code: Int
    let temperature: Double
    /// 云遮住了多少，0...100。
    let cloudCover: Double
    /// 每小时多少公里。
    let wind: Double
    let takenAt: Date

    /// 太久以前的天气不算数，就当不知道。
    static let usefulFor: TimeInterval = 3 * 3600

    func isUseful(at now: Date) -> Bool { abs(now.timeIntervalSince(takenAt)) < Self.usefulFor }

    enum Kind: Equatable, Sendable { case clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, storm }

    var kind: Kind {
        switch code {
        case 0, 1: return .clear
        case 2: return .partlyCloudy
        case 45, 48: return .fog
        case 51...57: return .drizzle
        case 61...67, 80...82: return .rain
        case 71...77, 85, 86: return .snow
        case 95...99: return .storm
        default: return .cloudy
        }
    }

    /// 雨或雪下得多大，0...1。
    var strength: Double {
        switch code {
        case 51, 56: return 0.22
        case 53: return 0.3
        case 55, 57: return 0.4
        case 61, 66, 80: return 0.5
        case 63, 81: return 0.7
        case 65, 67, 82: return 1
        case 71, 77, 85: return 0.5
        case 73: return 0.75
        case 75, 86: return 1
        case 95...99: return 0.95
        default: return [.drizzle, .rain, .snow].contains(kind) ? 0.5 : 0
        }
    }

    var title: String {
        switch code {
        case 0: return "晴"
        case 1: return "晴，有一点云"
        case 2: return "多云"
        case 45, 48: return "有雾"
        case 51...57: return "毛毛雨"
        case 61, 66: return "小雨"
        case 63: return "中雨"
        case 65, 67: return "大雨"
        case 71: return "小雪"
        case 73, 77: return "下雪"
        case 75: return "大雪"
        case 80, 81: return "阵雨"
        case 82: return "大阵雨"
        case 85, 86: return "阵雪"
        case 95...99: return "雷雨"
        default: return "阴"
        }
    }

    /// 例如「小雨 · 12°」。
    var line: String { "\(title) · \(Int(temperature.rounded()))°" }

    func icon(isNight: Bool) -> String {
        switch kind {
        case .clear: return isNight ? "moon.stars.fill" : "sun.max.fill"
        case .partlyCloudy: return isNight ? "cloud.moon.fill" : "cloud.sun.fill"
        case .cloudy: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .rain: return "cloud.rain.fill"
        case .snow: return "cloud.snow.fill"
        case .storm: return "cloud.bolt.rain.fill"
        }
    }
}

/// 海上的天空和天气，App 和小组件都照着它画。除了太阳的方向，都是 0...1。
struct SeaSky: Equatable, Sendable {
    /// 太阳或月亮在画面里的左右和高低。
    var sunX = 0.3
    var sunY = 0.27
    var night = 0.0
    /// 日出日落前后的红色。
    var dusk = 0.0
    /// 太阳或月亮有多亮。天刚黑、月亮还没出来时是 0。
    var shine = 1.0
    var cloud = 0.25
    var rain = 0.0
    var snow = 0.0
    var fog = 0.0
    var storm = 0.0
    /// 浪比平时大几倍，由风决定。
    var waves = 1.0

    init() {}

    init(at date: Date, place: Place, weather: Weather?) {
        let sun = SunPosition(at: date, place: place)
        let height = sun.elevation
        // 眼睛看暗处比亮处敏感，所以一开始黑得快。
        night = 1 - pow(Self.smooth(-12, -3, height), 2.2)
        dusk = 1 - Self.smooth(3, 15, height)
        if height > -7 {
            // 面朝中午太阳的方向看海：北半球早上太阳在左边，傍晚在右边。
            sunX = -0.36 * sun.eastward * (place.latitude < 0 ? -1 : 1)
            sunY = height > 0 ? 0.32 * (1 - exp(-height / 13)) : height * 0.0245
            shine = Self.smooth(-5, 1, height)
        } else {
            sunX = 0.32
            sunY = 0.30
            shine = 1 - Self.smooth(-12, -7.5, height)
        }

        guard let weather, weather.isUseful(at: date) else { return }
        cloud = min(1, max(0, weather.cloudCover / 100))
        waves = min(1.5, max(0.75, 0.75 + weather.wind / 60))
        switch weather.kind {
        case .clear: cloud = min(cloud, 0.4)
        case .partlyCloudy: cloud = min(0.65, max(0.45, cloud))
        case .cloudy: cloud = max(0.85, cloud)
        case .fog:
            cloud = max(0.8, cloud)
            fog = 1
        case .drizzle, .rain:
            cloud = max(0.9, cloud)
            rain = weather.strength
        case .snow:
            cloud = max(0.9, cloud)
            snow = weather.strength
        case .storm:
            cloud = 1
            rain = weather.strength
            storm = 1
            waves = max(1.35, waves)
        }
    }

    /// 天空是不是暗的。暗的时候上面的字用白色。这几个数是量过画面亮度定的。
    var isDark: Bool { night > 0.35 || rain + 0.4 * dusk > 0.8 }

    /// 小组件用哪张事先算好的图。
    var pictureName: String {
        let bad = rain > 0 ? "Rain" : snow > 0 ? "Snow" : cloud >= 0.7 ? "Cloudy" : ""
        if night > 0.35 { return "SeaNight" + bad }
        return bad.isEmpty && dusk > 0.7 ? "SeaDusk" : "SeaDay" + bad
    }

    /// 慢慢变成另一种天气，不会一下子跳过去。part 是 0...1。
    func moved(toward other: SeaSky, by part: Double) -> SeaSky {
        var result = self
        for field in [\SeaSky.sunX, \.sunY, \.night, \.dusk, \.shine, \.cloud, \.rain, \.snow, \.fog, \.storm, \.waves] {
            let next = self[keyPath: field] + (other[keyPath: field] - self[keyPath: field]) * part
            result[keyPath: field] = abs(next - other[keyPath: field]) < 0.0005 ? other[keyPath: field] : next
        }
        return result
    }

    private static func smooth(_ low: Double, _ high: Double, _ value: Double) -> Double {
        let x = min(1, max(0, (value - low) / (high - low)))
        return x * x * (3 - 2 * x)
    }
}

/// 雷雨时的闪电。隔几秒一次，每次闪两下就停，不会一直闪。
struct Lightning: Equatable, Sendable {
    /// 现在有多亮，0...1。
    private(set) var flash = 0.0
    /// 第几道，用来决定位置和形状。
    private(set) var count = 0
    private var wait = 2.5
    private var age = 10.0
    private var state: UInt32

    static let shortestWait = 5.0

    init(seed: UInt32 = 7) { state = seed }

    mutating func step(_ seconds: Double, storm: Double) {
        let dt = min(max(0, seconds), 0.1)
        age += dt
        if storm > 0.5 {
            wait -= dt
            if wait <= 0 {
                count += 1
                age = 0
                state = state &* 1_664_525 &+ 1_013_904_223
                wait = Self.shortestWait + 9 * Double(state >> 8) / Double(UInt32.max >> 8)
            }
        }
        let second = age - 0.16
        flash = min(1, max(exp(-age * 13), second > 0 ? 0.75 * exp(-second * 6) : 0)) * min(1, max(0, storm))
        if flash < 0.004 { flash = 0 }
    }
}

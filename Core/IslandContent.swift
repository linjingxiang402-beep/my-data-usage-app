import Foundation

/// 灵动岛和锁屏上的内容。系统会把它存起来自己画，所以只放画面上要用的，不放账号。
struct IslandContent: Codable, Hashable, Sendable {
    let title: String
    let number: String
    let unit: String
    let total: String
    let today: String
    let perDay: String
    let daysUntilReset: Int
    /// 剩余占总量的比例，0...1。
    let fraction: Double
    let isLow: Bool
    /// 几点的数据。
    let freshness: String
    /// 锁屏上用哪张海的图。
    let pictureName: String

    init(_ summary: UsageSummary, sky: SeaSky) {
        title = summary.isFromEarlierMonth ? "上月剩余" : "本月剩余"
        number = summary.remaining.number
        unit = summary.remaining.unit
        total = summary.total.text
        today = summary.today
        perDay = summary.perDay
        daysUntilReset = summary.daysUntilReset
        fraction = summary.remainingFraction
        isLow = summary.isLow
        freshness = summary.freshness
        pictureName = sky.pictureName
    }

    /// 灵动岛收起来时地方很小，写成「196.8G」。
    var compact: String { number + unit.prefix(1) }
}

/// 苹果规定一次最多显示 8 小时。过了一半就趁机重新开始，又有 8 小时。
enum IslandClock {
    static let restartAfter: TimeInterval = 4 * 3600

    static func shouldRestart(startedAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(startedAt)
        // 手机时间往回调过时，也重新开始。
        return age < 0 || age >= restartAfter
    }
}

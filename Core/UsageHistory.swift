import Foundation

/// 每天用了多少。接口只给「本月累计」，所以每次读取后用累计数的增加量算出当天用量。
struct UsageHistory: Codable, Equatable, Sendable {
    struct Day: Codable, Equatable, Sendable {
        /// "2026-01-14"
        var day: String
        var usedMB: Double
        /// 有值表示这天是从这个时间才开始记的，之前用掉的不知道。
        var countedFrom: Date?
        /// 最近一次读到的本月累计数。
        var counterMB: Double
        var lastReadingAt: Date
    }

    /// 一个月一共用了多少，就是那个月最后一次读到的累计数。
    struct Month: Codable, Equatable, Sendable {
        /// "2026-12"
        var month: String
        var usedMB: Double
    }

    /// 今天某个时间读到的累计用量，用来画今天的曲线。
    struct Point: Codable, Equatable, Sendable {
        var at: Date
        /// 今天到这时一共用了多少。
        var usedMB: Double
    }

    static let keptDays = 40
    static let keptMonths = 12

    private(set) var days: [Day] = []
    /// 旧版本存的数据没有这一项。必须是可选的，不然旧记录会读不出来。
    private(set) var months: [Month]?
    /// 只有今天的。和上面一样，旧数据里没有。
    private(set) var todayPoints: [Point]?

    subscript(key: String) -> Day? {
        days.last { $0.day == key }
    }

    mutating func record(_ reading: UsageReading, calendar: BillingCalendar) {
        let today = calendar.dayKey(reading.takenAt)
        let yesterday = calendar.dayKey(calendar.day(-1, from: reading.takenAt))
        // 手机时间被调到将来又调回来时，去掉那些「将来」的记录。
        days.removeAll { $0.day > today }

        if var last = days.last, last.day == today {
            last.usedMB += Self.increase(from: last, to: reading, calendar: calendar)
            last.counterMB = reading.usedMB
            last.lastReadingAt = reading.takenAt
            days[days.count - 1] = last
        } else if let last = days.last, last.day == yesterday {
            days.append(Day(day: today, usedMB: Self.increase(from: last, to: reading, calendar: calendar),
                            countedFrom: nil, counterMB: reading.usedMB, lastReadingAt: reading.takenAt))
        } else {
            // 第一次用，或者中间有几天没记录：不知道之前的用量是哪天的，从现在开始记。
            days.append(Day(day: today, usedMB: 0, countedFrom: reading.takenAt,
                            counterMB: reading.usedMB, lastReadingAt: reading.takenAt))
        }
        settleNewMonth(reading, calendar: calendar)
        recordMonth(reading, calendar: calendar)
        recordPoint(reading, calendar: calendar)
        if days.count > Self.keptDays {
            days.removeFirst(days.count - Self.keptDays)
        }
    }

    /// 运营商在 1 号零点过后才把累计数清零。清零之前增加的那点，记在上个月的账上，
    /// 所以这个月每天加起来不会超过本月累计。多出来的还给上个月最后一天。
    private mutating func settleNewMonth(_ reading: UsageReading, calendar: BillingCalendar) {
        let today = calendar.dayKey(reading.takenAt)
        guard calendar.dayOfMonth(reading.takenAt) <= 3,
              let first = days.firstIndex(where: { $0.day.prefix(7) == today.prefix(7) }) else { return }
        var excess = days[first...].reduce(0) { $0 + $1.usedMB } - reading.usedMB
        guard excess > 0 else { return }

        let lastOfMonth = calendar.dayKey(calendar.day(-calendar.dayOfMonth(reading.takenAt), from: reading.takenAt))
        for index in first..<days.count where excess > 0 {
            let moved = min(excess, days[index].usedMB)
            days[index].usedMB -= moved
            excess -= moved
            if first > 0, days[first - 1].day == lastOfMonth { days[first - 1].usedMB += moved }
        }
    }

    private mutating func recordPoint(_ reading: UsageReading, calendar: BillingCalendar) {
        let today = calendar.dayKey(reading.takenAt)
        guard let used = self[today]?.usedMB else { return }
        // 月初清零会让今天的数字变小，之前的点就不对了。
        var points = (todayPoints ?? []).filter {
            calendar.dayKey($0.at) == today && $0.at < reading.takenAt && $0.usedMB <= used
        }
        points.append(Point(at: reading.takenAt, usedMB: used))
        todayPoints = Array(points.suffix(200))
    }

    private mutating func recordMonth(_ reading: UsageReading, calendar: BillingCalendar) {
        let thisMonth = calendar.monthKey(reading.takenAt)
        var totals = [String: Double]()
        // 刚升级上来时，从每天的记录里补出之前的月份。
        for day in days where months == nil { totals[String(day.day.prefix(7))] = day.counterMB }
        for month in months ?? [] { totals[month.month] = month.usedMB }

        if isWaitingForReset(reading, calendar: calendar) {
            totals[thisMonth] = nil
            totals[calendar.monthKey(calendar.day(-1, from: reading.takenAt))] = reading.usedMB
        } else {
            totals[thisMonth] = reading.usedMB
        }
        months = totals.filter { $0.key <= thisMonth }.sorted { $0.key < $1.key }.suffix(Self.keptMonths)
            .map { Month(month: $0.key, usedMB: $0.value) }
    }

    /// 已经是 1 号了，但累计数还是接着上个月的，没有清零。
    func isWaitingForReset(_ reading: UsageReading, calendar: BillingCalendar) -> Bool {
        guard calendar.dayOfMonth(reading.takenAt) == 1,
              let yesterday = self[calendar.dayKey(calendar.day(-1, from: reading.takenAt))] else { return false }
        // 上个月用得很少的话，光看数字分不出来，就当作已经清零。
        return yesterday.counterMB >= 1024 && reading.usedMB >= yesterday.counterMB
    }

    private static func increase(from last: Day, to reading: UsageReading, calendar: BillingCalendar) -> Double {
        if reading.usedMB >= last.counterMB { return reading.usedMB - last.counterMB }
        // 累计数变小：月初而且小了很多，是重置了，新数字就是重置后用掉的。
        // 其他时候是运营商的小修正，不能算成用量。
        let nearReset = !calendar.isSameMonth(last.lastReadingAt, reading.takenAt)
            || calendar.dayOfMonth(reading.takenAt) <= 3
        return nearReset && reading.usedMB < last.counterMB / 2 ? reading.usedMB : 0
    }
}

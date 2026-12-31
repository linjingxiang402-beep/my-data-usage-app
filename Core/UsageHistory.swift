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

    static let keptDays = 40

    private(set) var days: [Day] = []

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
        if days.count > Self.keptDays {
            days.removeFirst(days.count - Self.keptDays)
        }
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

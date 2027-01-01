import Foundation

/// 「今天」「这个月」都按西班牙时间算，因为流量是按西班牙时间每月 1 号重置的。
struct BillingCalendar: Sendable {
    let calendar: Calendar

    init() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid") ?? .current
        self.calendar = calendar
    }

    /// 例如 "2026-01-14"，可以直接按文字比较先后。
    func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// 例如 "2026-01"。
    func monthKey(_ date: Date) -> String { String(dayKey(date).prefix(7)) }

    /// 这个月的每一天。
    func daysOfMonth(_ date: Date) -> [Date] {
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        return (1...count).map { day($0 - dayOfMonth(date), from: date) }
    }

    func day(_ offset: Int, from date: Date) -> Date {
        // 从中午开始加减，避开夏令时切换的那一小时。
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        return calendar.date(byAdding: .day, value: offset, to: noon) ?? date
    }

    func startOfNextDay(after date: Date) -> Date {
        calendar.startOfDay(for: day(1, from: date))
    }

    /// 离下个月 1 号还有几天，今天也算在内。1 月 14 日是 18 天，1 月 31 日是 1 天。
    func daysUntilReset(_ date: Date) -> Int {
        let length = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        return length - calendar.component(.day, from: date) + 1
    }

    /// 下个月 1 号零点。
    func nextReset(after date: Date) -> Date {
        calendar.startOfDay(for: day(daysUntilReset(date), from: date))
    }

    func isSameMonth(_ a: Date, _ b: Date) -> Bool {
        calendar.isDate(a, equalTo: b, toGranularity: .month)
    }

    func dayOfMonth(_ date: Date) -> Int {
        calendar.component(.day, from: date)
    }

    func weekdayName(_ date: Date) -> String {
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        return names[calendar.component(.weekday, from: date) - 1]
    }
}

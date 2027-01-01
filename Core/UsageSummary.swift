import Foundation

/// App 和小组件要显示的全部内容。所有计算都在这里做完，界面只负责画。
struct UsageSummary: Equatable, Sendable {
    struct Bar: Equatable, Identifiable, Sendable {
        /// 日期，例如 "2026-01-14"。
        let id: String
        let label: String
        /// nil 表示那天没有记录，不等于 0。
        let usedMB: Double?
        /// 0...1，相对这 7 天里用得最多的那天。
        let height: Double

        var valueText: String { usedMB.map(DataAmount.short) ?? "–" }
    }

    /// 总量里的一份，例如「上月留下」。
    struct Part: Equatable, Identifiable, Sendable {
        let title: String
        let text: String

        var id: String { title }

        init(_ title: String, _ part: UsageParts.Part) {
            self.title = title
            text = part.totalMB > 0
                ? "还剩 \(DataAmount(megabytes: part.remainingMB).text)，共 \(DataAmount.total(megabytes: part.totalMB).text)"
                : "没有"
        }
    }

    static let unknown = "–"

    let remaining: DataAmount
    let used: DataAmount
    let total: DataAmount
    /// 剩余占总量的比例，0...1。
    let remainingFraction: Double
    let isLow: Bool
    /// 分不清总量由哪几份组成时是空的。
    let parts: [Part]
    let hasCarriedOver: Bool

    let today: String
    let perDay: String
    let daysUntilReset: Int
    let bars: [Bar]

    /// 例如「23:40 更新」或「数据是 1月14日 23:10 的」。
    let freshness: String
    let isStale: Bool
    /// 数据还是上个月的，重置后还没读到新数据。
    let isFromEarlierMonth: Bool
    /// 今天的记录不是从零点开始时，说明从几点开始。
    let todayNote: String?

    /// 剩余不到一成就变红。
    static let lowFraction = 0.1

    init?(usage: UsageData, lastFetchFailed: Bool, now: Date,
          calendar: BillingCalendar = BillingCalendar(), clock: TimeZone = .current) {
        guard let reading = usage.reading else { return nil }

        remaining = DataAmount(megabytes: reading.remainingMB)
        used = DataAmount(megabytes: reading.usedMB)
        total = DataAmount.total(megabytes: reading.totalMB)
        remainingFraction = reading.totalMB > 0 ? min(1, reading.remainingMB / reading.totalMB) : 0
        isLow = remainingFraction < Self.lowFraction

        daysUntilReset = calendar.daysUntilReset(now)
        isFromEarlierMonth = !calendar.isSameMonth(reading.takenAt, now)
        // 数据还是上个月的时候，「上月」「本月」会说错，所以不显示。
        let known = isFromEarlierMonth ? nil : reading.parts
        hasCarriedOver = known.map { $0.carried.totalMB > 0 } ?? false
        parts = known.map { known in
            [Part("上月留下", known.carried), Part("本月套餐", known.plan)]
                + (known.other.totalMB > 0 ? [Part("其他流量包", known.other)] : [])
        } ?? []
        perDay = isFromEarlierMonth
            ? Self.unknown
            : DataAmount(megabytes: reading.remainingMB / Double(daysUntilReset)).text

        let todayKey = calendar.dayKey(now)
        let todayRecord = usage.history[todayKey]
        today = todayRecord.map { DataAmount(megabytes: $0.usedMB).text } ?? Self.unknown
        todayNote = todayRecord?.countedFrom.map {
            "今天从 \(Self.time($0, clock)) 才开始记，之前用掉的没算进去。"
        }

        let week = (-6...0).map { calendar.day($0, from: now) }
        let amounts = week.map { usage.history[calendar.dayKey($0)]?.usedMB }
        let highest = amounts.compactMap { $0 }.max() ?? 0
        bars = zip(week, amounts).map { date, amount in
            let key = calendar.dayKey(date)
            return Bar(id: key, label: key == todayKey ? "今天" : calendar.weekdayName(date),
                       usedMB: amount, height: highest > 0 ? (amount ?? 0) / highest : 0)
        }

        isStale = lastFetchFailed || calendar.dayKey(reading.takenAt) != todayKey
        freshness = isStale
            ? "数据是 \(Self.dateAndTime(reading.takenAt, clock)) 的"
            : "\(Self.time(reading.takenAt, clock)) 更新"
    }

    /// 钟点按手机所在的时区显示。
    private static func time(_ date: Date, _ zone: TimeZone) -> String {
        let parts = components(date, zone)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private static func dateAndTime(_ date: Date, _ zone: TimeZone) -> String {
        let parts = components(date, zone)
        return "\(parts.month ?? 0)月\(parts.day ?? 0)日 \(time(date, zone))"
    }

    private static func components(_ date: Date, _ zone: TimeZone) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.dateComponents([.month, .day, .hour, .minute], from: date)
    }
}

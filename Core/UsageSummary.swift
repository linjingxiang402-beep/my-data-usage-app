import Foundation

/// App 和小组件要显示的全部内容。所有计算都在这里做完，界面只负责画。
struct UsageSummary: Equatable, Sendable {
    struct Bar: Equatable, Identifiable, Sendable {
        /// 日期，例如 "2026-01-14"。
        let id: String
        let label: String
        /// 完整的日期，例如「1月14日 周四」。
        let title: String
        /// nil 表示那天没有记录，不等于 0。
        let usedMB: Double?
        /// 0...1，相对这几天里用得最多的那天。
        let height: Double
        let isToday: Bool
        /// 还没到的日子。
        let isFuture: Bool

        var valueText: String { usedMB.map(DataAmount.short) ?? "–" }
    }

    /// 一个月一共用了多少。
    struct Month: Equatable, Identifiable, Sendable {
        /// 例如 "2026-12"。
        let id: String
        let label: String
        let text: String
        /// 0...1，相对用得最多的那个月。
        let fraction: Double
        /// 这个月还没过完。
        let isCurrent: Bool
    }

    /// 总量里的一份，例如「上月留下」。
    struct Part: Equatable, Identifiable, Sendable {
        let title: String
        let text: String
        /// 这一份还剩几成，0...1。
        let fraction: Double
        /// 剩下的占全部总量的比例，用来把几份画在同一根条上。
        let share: Double
        /// 只写还剩多少。
        let remaining: String

        var id: String { title }

        init(_ title: String, _ part: UsageParts.Part, of totalMB: Double) {
            self.title = title
            fraction = part.totalMB > 0 ? min(1, part.remainingMB / part.totalMB) : 0
            share = totalMB > 0 ? min(1, part.remainingMB / totalMB) : 0
            remaining = part.totalMB > 0 ? DataAmount(megabytes: part.remainingMB).text : "目前没有"
            text = part.totalMB > 0
                ? "还剩 \(DataAmount(megabytes: part.remainingMB).text)，共 \(DataAmount.total(megabytes: part.totalMB).text)"
                : "目前没有"
        }
    }

    /// 照最近几天的用法，够不够用到月底。
    enum Outlook: Equatable, Sendable {
        /// 记录还不够，要再记几天。
        case needsDays(Int)
        case enough
        /// 大概哪天用完。
        case runsOut(String)

        var text: String {
            switch self {
            case .needsDays(let days): return "再记 \(days) 天，就能估算够不够用到月底。"
            case .enough: return "照最近几天的用法，够用到月底。"
            case .runsOut(let day): return "照最近几天的用法，大概\(day)就用完了。"
            }
        }

        /// 放在小标签里的短说法。
        var short: String {
            switch self {
            case .needsDays(let days): return "再记 \(days) 天可估算"
            case .enough: return "够用到月底"
            case .runsOut(let day): return day == "今天" ? "今天会用完" : "约\(day.trimmingCharacters(in: .whitespaces))用完"
            }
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
    /// 数据太旧、估算没有意义时是 nil。
    let outlook: Outlook?
    /// 点进去以后的那几页要用的内容。
    let details: UsageDetails
    /// 最近 7 天。
    let bars: [Bar]
    /// 这个月从 1 号到最后一天。
    let monthBars: [Bar]
    /// 最近半年，旧的在前。
    let months: [Month]

    /// 例如「23:40 更新」或「数据是 1月14日 23:10 的」。
    let freshness: String
    let isStale: Bool
    /// 数据还是上个月的，重置后还没读到新数据。
    let isFromEarlierMonth: Bool
    /// 今天的记录不是从零点开始时，说明从几点开始。
    let todayNote: String?

    /// 锁屏时间上方的那一行。
    var lockScreenLine: String {
        isStale ? "\(remaining.text) · \(freshness)" : "还剩 \(remaining.text) · 今天 \(today)"
    }

    /// 剩余不到一成就变红。
    static let lowFraction = 0.1
    static let shownMonths = 6
    /// 至少有几个完整的天才估算。
    static let outlookDays = 3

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
            || usage.history.isWaitingForReset(reading, calendar: calendar)
        // 数据还是上个月的时候，「上月」「本月」会说错，所以不显示。
        let known = isFromEarlierMonth ? nil : reading.parts
        hasCarriedOver = known.map { $0.carried.totalMB > 0 } ?? false
        parts = known.map { known in
            [Part("上月留下", known.carried, of: reading.totalMB), Part("本月套餐", known.plan, of: reading.totalMB)]
                + (known.other.totalMB > 0 ? [Part("其他流量包", known.other, of: reading.totalMB)] : [])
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

        details = UsageDetails(reading, usage.history, isCurrent: !isFromEarlierMonth, now: now,
                               calendar: calendar, clock: clock)
        bars = Self.bars((-6...0).map { calendar.day($0, from: now) }, usage.history, calendar, now: now) { date in
            calendar.dayKey(date) == todayKey ? "今天" : calendar.weekdayName(date)
        }
        monthBars = Self.bars(calendar.daysOfMonth(now), usage.history, calendar, now: now) { String(calendar.dayOfMonth($0)) }

        let totals = (usage.history.months ?? []).suffix(Self.shownMonths)
        let most = totals.map(\.usedMB).max() ?? 0
        months = totals.map { month in
            Month(id: month.month, label: "\(Int(month.month.suffix(2)) ?? 0)月",
                  text: DataAmount(megabytes: month.usedMB).text,
                  fraction: most > 0 ? month.usedMB / most : 0,
                  isCurrent: month.month == calendar.monthKey(now))
        }

        outlook = isFromEarlierMonth || calendar.dayKey(reading.takenAt) != todayKey
            ? nil
            : Self.outlook(reading, usage.history, now: now, calendar: calendar)

        isStale = lastFetchFailed || calendar.dayKey(reading.takenAt) != todayKey
        freshness = isStale
            ? "数据是 \(Self.dateAndTime(reading.takenAt, clock)) 的"
            : "\(Self.time(reading.takenAt, clock)) 更新"
    }

    private static func bars(_ dates: [Date], _ history: UsageHistory, _ calendar: BillingCalendar,
                             now: Date, label: (Date) -> String) -> [Bar] {
        let amounts = dates.map { history[calendar.dayKey($0)]?.usedMB }
        let highest = amounts.compactMap { $0 }.max() ?? 0
        let today = calendar.dayKey(now)
        return zip(dates, amounts).map { date, amount in
            let parts = calendar.calendar.dateComponents([.month, .day], from: date)
            return Bar(id: calendar.dayKey(date), label: label(date),
                       title: "\(parts.month ?? 0)月\(parts.day ?? 0)日 \(calendar.weekdayName(date))",
                       usedMB: amount, height: highest > 0 ? (amount ?? 0) / highest : 0,
                       isToday: calendar.dayKey(date) == today, isFuture: calendar.dayKey(date) > today)
        }
    }

    private static func outlook(_ reading: UsageReading, _ history: UsageHistory, now: Date,
                                calendar: BillingCalendar) -> Outlook? {
        guard reading.remainingMB > 0 else { return nil }
        // 只算前 7 天里从零点记到零点的。今天还没过完，不算。
        let complete = (1...7).compactMap { history[calendar.dayKey(calendar.day(-$0, from: now))] }
            .filter { $0.countedFrom == nil }
        guard complete.count >= outlookDays else { return .needsDays(outlookDays - complete.count) }
        let perDay = complete.reduce(0) { $0 + $1.usedMB } / Double(complete.count)
        guard perDay > 0 else { return .enough }
        let end = now.addingTimeInterval(min(reading.remainingMB / perDay, 400) * 86400)
        guard end < calendar.nextReset(after: now) else { return .enough }
        guard calendar.dayKey(end) != calendar.dayKey(now) else { return .runsOut("今天") }
        let parts = calendar.calendar.dateComponents([.month, .day], from: end)
        return .runsOut(" \(parts.month ?? 0)月\(parts.day ?? 0)日 ")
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

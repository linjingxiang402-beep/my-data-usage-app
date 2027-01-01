import Foundation

/// 「今天」「够不够用」「重置日期」这几页要显示的内容。
struct UsageDetails: Equatable, Sendable {
    /// 折线上的一个点。
    struct Point: Equatable, Sendable {
        /// 0...1，从左到右。
        let x: Double
        /// 单位是 MB。
        let megabytes: Double
    }

    // MARK: 今天

    let todayMB: Double?
    /// 今天一开始平均可以用多少。数据是上个月的时候是 nil。
    let todayAllowanceMB: Double?
    /// 横坐标是一天里的时间，零点是 0。
    let todayLine: [Point]
    let yesterdayMB: Double?

    // MARK: 这个月

    let dayOfMonth: Int
    let daysInMonth: Int
    /// 例如「2月1日」。
    let resetDay: String
    /// 月历上 1 号前面空几格，一周从周一开始。
    let leadingBlanks: Int
    /// 只算记录完整的日子，不算今天。
    let averageMB: Double?
    /// 用得最多的那天，例如「1月10日」。
    let busiestDay: String?
    /// 这个月过去的日子里有几天没有记录。
    let missingDays: Int

    // MARK: 够不够用

    let remainingMB: Double
    let totalMB: Double
    /// 每天结束时还剩多少，横坐标是这个月过了多少。
    let remainingLine: [Point]
    /// 今天的位置，0...1。
    let monthProgress: Double
    private let daysLeft: Double
    private let month: Int

    /// 今天用掉了今天额度的几成，可以超过 1。
    var todayFraction: Double? {
        guard let todayMB, let todayAllowanceMB, todayAllowanceMB > 0 else { return nil }
        return todayMB / todayAllowanceMB
    }

    init(_ reading: UsageReading, _ history: UsageHistory, isCurrent: Bool, now: Date,
         calendar: BillingCalendar, clock: TimeZone) {
        let today = calendar.dayKey(now)
        todayMB = history[today]?.usedMB
        yesterdayMB = history[calendar.dayKey(calendar.day(-1, from: now))]?.usedMB

        let days = calendar.daysOfMonth(now)
        daysInMonth = days.count
        dayOfMonth = calendar.dayOfMonth(now)
        month = calendar.calendar.component(.month, from: now)
        let next = calendar.calendar.dateComponents([.month, .day], from: calendar.nextReset(after: now))
        resetDay = "\(next.month ?? 0)月\(next.day ?? 0)日"
        // weekday：周日是 1，周一是 2。
        leadingBlanks = (calendar.calendar.component(.weekday, from: days[0]) + 5) % 7

        remainingMB = reading.remainingMB
        totalMB = reading.totalMB
        todayAllowanceMB = isCurrent
            ? (reading.remainingMB + (todayMB ?? 0)) / Double(calendar.daysUntilReset(now)) : nil

        let midnight = calendar.calendar.startOfDay(for: now)
        todayLine = (history.todayPoints ?? []).filter { calendar.dayKey($0.at) == today }.map {
            Point(x: min(1, $0.at.timeIntervalSince(midnight) / 86400), megabytes: $0.usedMB)
        }

        let past = days.prefix(dayOfMonth - 1).map { history[calendar.dayKey($0)] }
        let complete = past.compactMap { $0 }.filter { $0.countedFrom == nil }
        averageMB = complete.isEmpty ? nil : complete.reduce(0) { $0 + $1.usedMB } / Double(complete.count)
        missingDays = past.filter { $0 == nil }.count
        let recorded = days.prefix(dayOfMonth).compactMap { history[calendar.dayKey($0)] }
        busiestDay = recorded.max { $0.usedMB < $1.usedMB }.flatMap { day in
            day.usedMB > 0 ? "\(Int(day.day.dropFirst(5).prefix(2)) ?? 0)月\(Int(day.day.suffix(2)) ?? 0)日" : nil
        }

        let length = Double(days.count)
        monthProgress = min(1, (Double(dayOfMonth - 1) + now.timeIntervalSince(midnight) / 86400) / length)
        daysLeft = length * (1 - monthProgress)
        var line = isCurrent ? [Point(x: 0, megabytes: reading.totalMB)] : []
        if isCurrent {
            for (index, day) in past.enumerated() {
                guard let day else { continue }
                line.append(Point(x: Double(index + 1) / length, megabytes: max(0, reading.totalMB - day.counterMB)))
            }
            line.append(Point(x: monthProgress, megabytes: reading.remainingMB))
        }
        remainingLine = line
    }

    /// 从现在起每天用这么多，到月底会怎样。
    struct Forecast: Equatable, Sendable {
        /// 月底还剩多少。不够用时是 0。
        let leftMB: Double
        /// 用完那天，例如「1月25日」。够用时是 nil。
        let emptyDay: String?
        /// 折线的终点。
        let end: Point
    }

    func forecast(perDayMB: Double) -> Forecast {
        let left = remainingMB - perDayMB * daysLeft
        guard left < 0, perDayMB > 0 else {
            return Forecast(leftMB: max(0, left), emptyDay: nil, end: Point(x: 1, megabytes: max(0, left)))
        }
        let x = monthProgress + remainingMB / perDayMB / Double(daysInMonth)
        let day = min(daysInMonth, Int(x * Double(daysInMonth)) + 1)
        return Forecast(leftMB: 0, emptyDay: "\(month)月\(day)日", end: Point(x: min(1, x), megabytes: 0))
    }
}

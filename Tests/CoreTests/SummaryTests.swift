import Foundation
import Testing
@testable import MyDataUsageCore

private func reading(_ usedMB: Double, _ date: Date) -> UsageReading {
    UsageReading(totalMB: 102400, usedMB: usedMB, takenAt: date)
}

private func history(_ readings: [(Double, Date)]) -> UsageHistory {
    var history = UsageHistory()
    for (used, date) in readings { history.record(reading(used, date), calendar: calendar) }
    return history
}

@Suite struct CalendarTests {
    @Test func 离重置还有几天() {
        #expect(calendar.daysUntilReset(at(1, 14)) == 18)
        #expect(calendar.daysUntilReset(at(1, 31, 23, 59)) == 1)
        #expect(calendar.daysUntilReset(at(2, 1, 0, 0)) == 28)
        #expect(calendar.daysUntilReset(at(2, 1, year: 2028)) == 29)
    }

    @Test func 夏令时那两天也不会算错() {
        // 2026 年西班牙 3 月 29 日少一小时，10 月 25 日多一小时。
        #expect(calendar.dayKey(calendar.day(-1, from: at(3, 30, 0, 30))) == "2026-03-29")
        #expect(calendar.dayKey(calendar.day(1, from: at(3, 28, 23, 30))) == "2026-03-29")
        #expect(calendar.dayKey(calendar.day(-1, from: at(10, 26, 0, 30))) == "2026-10-25")
        #expect(calendar.startOfNextDay(after: at(10, 25, 0, 30)) == at(10, 26, 0, 0))
    }
}

@Suite struct HistoryTests {
    @Test func 第一天从打开那刻开始记() {
        let h = history([(5000, at(1, 14, 10)), (5300, at(1, 14, 20))])
        #expect(h["2026-01-14"]?.usedMB == 300)
        #expect(h["2026-01-14"]?.countedFrom == at(1, 14, 10))
    }

    @Test func 第二天从前一天最后一次接着算() {
        let h = history([(5000, at(1, 14, 23, 40)), (5010, at(1, 15, 0, 10)), (5900, at(1, 15, 22))])
        #expect(h["2026-01-15"]?.usedMB == 900)
        #expect(h["2026-01-15"]?.countedFrom == nil)
    }

    @Test func 中间断了几天不会把用量全算到今天() {
        let h = history([(5000, at(1, 10)), (9000, at(1, 14, 9)), (9100, at(1, 14, 18))])
        #expect(h["2026-01-12"] == nil)
        #expect(h["2026-01-14"]?.usedMB == 100)
        #expect(h["2026-01-14"]?.countedFrom == at(1, 14, 9))
    }

    @Test func 每月一号重置() {
        // 零点过后运营商还没重置，几小时后才变小。
        let h = history([(20000, at(1, 31, 23, 40)), (20000, at(2, 1, 0, 10)), (50, at(2, 1, 4)), (400, at(2, 1, 20))])
        #expect(h["2026-02-01"]?.usedMB == 400)
        #expect(h["2026-01-31"]?.usedMB == 0)
        #expect(history([(20000, at(12, 31, 23)), (300, at(1, 1, 9, year: 2027))])["2027-01-01"]?.usedMB == 300)
    }

    @Test func 一号清零前增加的算在上个月() {
        // 真机上遇到过：本月一共 528 MB，「今天」却写成 665 MB。
        let before: [(Double, Date)] = [(19000, at(12, 31, 9)), (20000, at(12, 31, 23)), (20137, at(1, 1, 0, 20, year: 2027))]
        let h = history(before + [(528, at(1, 1, 13, 38, year: 2027))])
        #expect(h["2027-01-01"]?.usedMB == 528)
        #expect(h["2026-12-31"]?.usedMB == 1137)
        // 第二天才读到清零，或者旧版本已经记错了，也能改回来。
        let late = history(before + [(528, at(1, 1, 13, 38, year: 2027)), (900, at(1, 2, 10, year: 2027))])
        #expect(late.days.map(\.usedMB) == [1137, 528, 372])
        // 没有上个月的记录时，多出来的就不要了。
        #expect(history([(20000, at(1, 1, 0, 10)), (20100, at(1, 1, 1)), (50, at(1, 1, 9))]).days.map(\.usedMB) == [50])
    }

    @Test func 旧版本记错的一号会改回来() throws {
        let old = Data(#"""
        {"days":[{"day":"2026-12-31","usedMB":1000,"counterMB":20000,"lastReadingAt":0},
                 {"day":"2027-01-01","usedMB":665,"counterMB":528,"lastReadingAt":0}]}
        """#.utf8)
        var h = try JSONDecoder().decode(UsageHistory.self, from: old)
        h.record(reading(600, at(1, 1, 15, year: 2027)), calendar: calendar)
        #expect(h.days.map(\.usedMB) == [1137, 600])
    }

    @Test func 记下每个月一共用了多少() throws {
        let h = history([(20000, at(12, 31, 23)), (20137, at(1, 1, 0, 20, year: 2027)), (528, at(1, 1, 13, year: 2027)),
                         (900, at(1, 2, 10, year: 2027))])
        #expect(h.months == [.init(month: "2026-12", usedMB: 20137), .init(month: "2027-01", usedMB: 900)])
        // 只保留一年。
        let long = history((0..<14).map { (Double($0), calendar.calendar.date(byAdding: .month, value: $0, to: at(1, 15))!) })
        #expect(long.months?.count == 12)
        #expect(long.months?.last == .init(month: "2027-02", usedMB: 13))
    }

    @Test func 升级上来时补出之前的月份() throws {
        let old = Data(#"""
        {"days":[{"day":"2026-12-31","usedMB":1137,"counterMB":20000,"lastReadingAt":0},
                 {"day":"2027-01-01","usedMB":556,"counterMB":556,"lastReadingAt":0}]}
        """#.utf8)
        var h = try JSONDecoder().decode(UsageHistory.self, from: old)
        #expect(h.days.count == 2 && h.months == nil)
        h.record(reading(600, at(1, 1, 15, year: 2027)), calendar: calendar)
        #expect(h.months == [.init(month: "2026-12", usedMB: 20000), .init(month: "2027-01", usedMB: 600)])
        #expect(try JSONDecoder().decode(UsageHistory.self, from: JSONEncoder().encode(h)) == h)
    }

    @Test func 认得出一号还没清零() {
        let h = history([(20000, at(12, 31, 23))])
        func waiting(_ used: Double, _ date: Date, _ history: UsageHistory = h) -> Bool {
            history.isWaitingForReset(reading(used, date), calendar: calendar)
        }
        #expect(waiting(20137, at(1, 1, 0, 20, year: 2027)))
        #expect(!waiting(528, at(1, 1, 13, year: 2027)))
        #expect(!waiting(20137, at(1, 2, 9, year: 2027)))
        #expect(!waiting(700, at(1, 1, 9, year: 2027), history([(500, at(12, 31, 23))])))
        #expect(!waiting(20137, at(1, 1, 9, year: 2027), UsageHistory()))
    }

    @Test func 运营商小修正不会算成用量() {
        #expect(history([(5000, at(1, 14, 8)), (4990, at(1, 14, 9)), (5090, at(1, 14, 10))])["2026-01-14"]?.usedMB == 100)
        #expect(history([(5000, at(2, 2, 8)), (4990, at(2, 2, 9))])["2026-02-02"]?.usedMB == 0)
        #expect(history([(5000, at(1, 14, 8)), (10, at(1, 14, 9))])["2026-01-14"]?.usedMB == 0)
    }

    @Test func 手机时间调错又调回来() {
        let h = history([(5000, at(1, 14, 8)), (5100, at(6, 1)), (5200, at(1, 14, 9))])
        #expect(h.days.map(\.day) == ["2026-01-14"])
        #expect(h["2026-01-14"]?.usedMB == 200)
    }

    @Test func 只保留最近的记录() {
        let h = history((0..<100).map { (Double($0), calendar.day($0, from: at(1, 1))) })
        #expect(h.days.count == UsageHistory.keptDays)
        #expect(h.days.last?.day == "2026-04-10")
    }
}

@Suite struct AmountTests {
    @Test func 数字写法() {
        let cases: [(Double, String)] = [
            (0, "0 MB"), (0.4, "0 MB"), (900, "900 MB"), (1023.4, "1023 MB"), (1023.6, "1.00 GB"), (1024, "1.00 GB"),
            (5.27 * 1024, "5.27 GB"), (9.996 * 1024, "10.0 GB"), (80.4 * 1024, "80.4 GB"),
            (99.96 * 1024, "100 GB"), (250.4 * 1024, "250 GB"), (-5, "0 MB"),
        ]
        for (megabytes, text) in cases { #expect(DataAmount(megabytes: megabytes).text == text) }
        #expect(DataAmount.total(megabytes: 25 * 1024).text == "25 GB")
        #expect(DataAmount.total(megabytes: 5 * 1024).text == "5 GB")
        #expect(DataAmount.total(megabytes: 25.5 * 1024).text == "25.5 GB")
        #expect(DataAmount.total(megabytes: 200 * 1024).text == "200 GB")
        #expect(DataAmount.total(megabytes: 500).text == "500 MB")
        #expect(DataAmount.short(megabytes: 900) == "900M")
        #expect(DataAmount.short(megabytes: 1.56 * 1024) == "1.56G")
    }
}

@Suite struct SummaryTests {
    private func summary(_ scenario: DemoScenario) -> UsageSummary? {
        UsageSummary(usage: scenario.usage, lastFetchFailed: scenario.status.report?.isSuccess == false,
                     now: scenario.now, clock: madrid)
    }

    @Test func 和设计图上的数字一致() throws {
        let s = try #require(summary(.normal))
        #expect(s.remaining.text == "80.4 GB")
        #expect(s.used.text == "19.6 GB")
        #expect(s.total.text == "100 GB")
        #expect(s.today == "2.76 GB")
        #expect(s.perDay == "4.47 GB")
        #expect(s.daysUntilReset == 18)
        #expect(s.freshness == "23:40 更新")
        #expect(abs(s.remainingFraction - 0.804) < 0.0001)
        #expect(!s.isLow && !s.isStale)
        #expect(s.bars.map(\.label) == ["周五", "周六", "周日", "周一", "周二", "周三", "今天"])
        #expect(s.bars.map(\.valueText) == ["900M", "1.56G", "2.25G", "900M", "–", "900M", "2.76G"])
        #expect(s.bars.last?.height == 1)
    }

    @Test func 分开显示上月留下和本月套餐() throws {
        let s = try #require(summary(.normal))
        #expect(s.parts.map(\.title) == ["上月留下", "本月套餐"])
        #expect(s.parts.map(\.text) == ["还剩 10.4 GB，共 30 GB", "还剩 70.0 GB，共 70 GB"])
        #expect(s.hasCarriedOver)

        func lines(_ parts: UsageParts?, now: Date = at(1, 14)) -> [String] {
            let reading = UsageReading(totalMB: 102400, usedMB: 0, takenAt: at(1, 14), parts: parts)
            return UsageSummary(usage: UsageData(reading: reading), lastFetchFailed: false, now: now)!
                .parts.map { "\($0.title) \($0.text)" }
        }
        let gift = UsageParts(plan: .init(totalMB: 2048), other: .init(totalMB: 1024, usedMB: 512))
        #expect(lines(gift) == ["上月留下 目前没有", "本月套餐 还剩 2.00 GB，共 2 GB", "其他流量包 还剩 512 MB，共 1 GB"])
        #expect(lines(nil).isEmpty)
        // 还没读到新月份的数据时，「上月」「本月」会说错，不显示。
        #expect(lines(gift, now: at(2, 1)).isEmpty)
    }

    @Test func 估算够不够用到月底() throws {
        func outlook(_ perDay: Double, days: Int, remaining: Double = 50000) throws -> UsageSummary.Outlook? {
            // 第一天不完整，之后每天固定用量；今天是 1 月 14 日中午。
            var readings = (0...days).map { (Double($0) * perDay, calendar.day($0 - days - 1, from: at(1, 14))) }
            readings.append((Double(days) * perDay, at(1, 14)))
            let used = Double(days) * perDay
            let usage = UsageData(reading: UsageReading(totalMB: used + remaining, usedMB: used, takenAt: at(1, 14)),
                                  history: history(readings))
            return try #require(UsageSummary(usage: usage, lastFetchFailed: false, now: at(1, 14), clock: madrid)).outlook
        }
        #expect(try outlook(1000, days: 0) == .needsDays(3))
        #expect(try outlook(1000, days: 2) == .needsDays(1))
        #expect(try outlook(1000, days: 3) == .enough)
        #expect(try outlook(0, days: 5) == .enough)
        #expect(try outlook(5000, days: 5) == .runsOut(" 1月24日 "))
        #expect(try outlook(5000, days: 5, remaining: 1000) == .runsOut("今天"))
        #expect(try outlook(5000, days: 5, remaining: 0) == nil)
        // 离重置 17 天半：刚好不够和刚好够。
        #expect(try outlook(1000, days: 5, remaining: 17400) == .runsOut(" 1月31日 "))
        #expect(try outlook(1000, days: 5, remaining: 17600) == .enough)
        #expect(UsageSummary.Outlook.runsOut("今天").text == "照最近几天的用法，大概今天就用完了。")
        #expect(summary(.normal)?.outlook == .enough)
        #expect(summary(.stale)?.outlook == nil)
    }

    @Test func 一号还没清零时_不当成这个月的() throws {
        let now = at(2, 1, 0, 20)
        let usage = UsageData(reading: reading(50100, now), history: history([(50000, at(1, 31, 23)), (50100, now)]))
        let s = try #require(UsageSummary(usage: usage, lastFetchFailed: false, now: now, clock: madrid))
        #expect(s.isFromEarlierMonth)
        #expect(s.perDay == "–")
        #expect(s.outlook == nil)
    }

    @Test func 旧版本存的数据还能读() throws {
        let old = Data(#"{"reading":{"totalMB":1024,"usedMB":1,"takenAt":0},"history":{"days":[]}}"#.utf8)
        let usage = try JSONDecoder().decode(UsageData.self, from: old)
        #expect(usage.reading?.totalMB == 1024)
        #expect(usage.reading?.parts == nil)
    }

    @Test func 本月图表和每月对比() throws {
        let s = try #require(summary(.normal))
        #expect(s.monthBars.count == 31)
        #expect(s.monthBars.first?.id == "2027-01-01")
        #expect(s.monthBars[13].title == "1月14日 周四")
        #expect(s.monthBars[13].height == 1)
        #expect(s.monthBars[14].usedMB == nil)
        #expect(s.bars.last?.title == "1月14日 周四")
        #expect(s.months.map(\.label) == ["11月", "12月", "1月"])
        #expect(s.months.map(\.text) == ["62.3 GB", "88.1 GB", "19.6 GB"])
        #expect(s.months.map(\.isCurrent) == [false, false, true])
        #expect(s.months[1].fraction == 1)
        #expect(s.parts.map { ($0.fraction * 100).rounded() } == [35, 100])
        #expect(calendar.daysOfMonth(at(2, 28)).map(calendar.dayKey).last == "2026-02-28")
    }

    @Test func 快用完时变红() throws {
        let s = try #require(summary(.low))
        #expect(s.remaining.text == "5.27 GB")
        #expect(s.isLow)
        #expect(s.daysUntilReset == 3)
        #expect(s.today == "0 MB")
    }

    @Test func 读取失败时标明数据时间_今天显示横线() throws {
        let s = try #require(summary(.stale))
        #expect(s.freshness == "数据是 1月14日 23:10 的")
        #expect(s.remaining.text == "81.6 GB")
        #expect(s.perDay == "4.80 GB")
        #expect(s.daysUntilReset == 17)
        // 今天还没读到数据，不知道就是不知道，不能写 0。
        #expect(s.today == "–")
        #expect(s.bars.last?.usedMB == nil)
    }

    @Test func 没有数据就没有内容() { #expect(summary(.empty) == nil) }

    @Test func 数据是上个月的_不算每天可用() throws {
        let usage = UsageData(reading: reading(50000, at(1, 31, 23)), history: history([(50000, at(1, 31, 23))]))
        let s = try #require(UsageSummary(usage: usage, lastFetchFailed: true, now: at(2, 1, 9), clock: madrid))
        #expect(s.isFromEarlierMonth)
        #expect(s.perDay == "–")
        #expect(s.daysUntilReset == 28)
    }

    @Test func 超量和零总量不会出错() throws {
        let over = UsageData(reading: UsageReading(totalMB: 1024, usedMB: 2048, takenAt: at(1, 14)))
        let s = try #require(UsageSummary(usage: over, lastFetchFailed: false, now: at(1, 14), clock: madrid))
        #expect(s.remaining.text == "0 MB")
        #expect(s.remainingFraction == 0)
        let zero = UsageData(reading: UsageReading(totalMB: 0, usedMB: 0, takenAt: at(1, 14)))
        #expect(UsageSummary(usage: zero, lastFetchFailed: false, now: at(1, 14))?.remainingFraction == 0)
    }

    @Test func 第一天说明从几点开始记() throws {
        let usage = UsageData(reading: reading(100, at(1, 14, 14, 20)), history: history([(100, at(1, 14, 14, 20))]))
        let s = try #require(UsageSummary(usage: usage, lastFetchFailed: false, now: at(1, 14, 15), clock: madrid))
        #expect(s.todayNote == "今天从 14:20 才开始记，之前用掉的没算进去。")
        #expect(s.today == "0 MB")
    }
}

@Suite struct AlertTests {
    private func usage(remaining: Double, today: Double, _ date: Date = at(1, 14, 20)) -> UsageData {
        let start = 1000.0, used = start + today
        let first = UsageReading(totalMB: used + remaining, usedMB: start, takenAt: calendar.day(-1, from: date))
        let last = UsageReading(totalMB: used + remaining, usedMB: used, takenAt: date)
        var data = UsageData(reading: last)
        data.history.record(first, calendar: calendar)
        data.history.record(last, calendar: calendar)
        return data
    }

    private func settings(_ sent: [String] = []) -> AlertSettings {
        var settings = AlertSettings(isOn: true)
        for id in sent { settings.markSent(UsageAlert(id: id, title: "", body: "")) }
        return settings
    }

    private func ids(_ usage: UsageData, sent: [String] = [], now: Date = at(1, 14, 20)) -> [String] {
        UsageAlert.due(usage, settings: settings(sent), now: now).map(\.id)
    }

    @Test func 快用完时提醒_每月一次() {
        let low = usage(remaining: 100, today: 10)
        #expect(ids(low) == ["low-2026-01"])
        #expect(ids(low, sent: ["low-2026-01"]).isEmpty)
        #expect(ids(low, sent: ["low-2025-12"]) == ["low-2026-01"])
        #expect(UsageAlert.due(low, settings: settings(), now: at(1, 14, 20)).first?.body == "本月还剩 100 MB，离重置还有 18 天。")
        #expect(ids(usage(remaining: 50000, today: 10)).isEmpty)
    }

    @Test func 今天用得特别多时提醒_每天一次() {
        // 每天平均 3000 MB（18 天），今天用了 6000。
        let heavy = usage(remaining: 48000, today: 6000)
        #expect(ids(heavy) == ["heavy-2026-01-14"])
        #expect(ids(heavy, sent: ["heavy-2026-01-14"]).isEmpty)
        #expect(ids(usage(remaining: 49000, today: 5000)).isEmpty)
        // 平均每天只剩很少时，用几百 MB 不用提醒。
        #expect(ids(usage(remaining: 1800, today: 900)).isEmpty)
    }

    @Test func 旧数据和月初没清零时不提醒() {
        #expect(ids(usage(remaining: 100, today: 10), now: at(1, 15, 8)).isEmpty)
        #expect(ids(UsageData()).isEmpty)
        let night = at(2, 1, 0, 20)
        #expect(ids(usage(remaining: 100, today: 200, night), now: night) == ["low-2026-02"])
        var waiting = UsageData(reading: UsageReading(totalMB: 50000, usedMB: 49900, takenAt: night))
        waiting.history.record(UsageReading(totalMB: 50000, usedMB: 49800, takenAt: at(1, 31, 23)), calendar: calendar)
        waiting.history.record(waiting.reading!, calendar: calendar)
        #expect(ids(waiting, now: night).isEmpty)
    }

    @Test func 没打开就不提醒_打开后先由小组件试发一条() {
        let low = usage(remaining: 100, today: 10)
        #expect(UsageAlert.due(low, settings: AlertSettings(), fromWidget: true, now: at(1, 14, 20)).isEmpty)
        var on = AlertSettings()
        on.turn(on: true)
        #expect(UsageAlert.due(UsageData(), settings: on, now: at(1, 14, 20)).isEmpty)
        #expect(UsageAlert.due(UsageData(), settings: on, fromWidget: true, now: at(1, 14, 20)) == [.trial])
        on.markSent(.trial)
        #expect(UsageAlert.due(UsageData(), settings: on, fromWidget: true, now: at(1, 14, 20)).isEmpty)
        on.turn(on: false)
        #expect(!on.isOn && !on.needsTrial)
    }

    @Test func 每件事只发一次_发不出去下次再发() async throws {
        let store = temporaryStore()
        let service = RefreshService(vault: MemoryVault(nil), store: store, api: PepephoneAPI(transport: FakeServer([])),
                                     now: { at(1, 14, 20) })
        try store.saveUsage(usage(remaining: 100, today: 10))
        var sent: [String] = []
        struct Denied: Error {}

        await service.sendDueAlerts(fromWidget: true) { sent.append($0.id) }
        #expect(sent.isEmpty)
        try store.changeAlerts { $0.turn(on: true) }
        await service.sendDueAlerts(fromWidget: true) { _ in throw Denied() }
        #expect(try store.loadAlerts().needsTrial)
        await service.sendDueAlerts(fromWidget: false) { sent.append($0.id) }
        #expect(sent == ["low-2026-01"])
        await service.sendDueAlerts(fromWidget: true) { sent.append($0.id) }
        await service.sendDueAlerts(fromWidget: true) { sent.append($0.id) }
        #expect(sent == ["low-2026-01", "trial"])

        try store.clear()
        #expect(try store.loadAlerts() == AlertSettings())
    }

    @Test func 只记住最近发过的() {
        let many = settings((0..<15).map(String.init))
        #expect(many.sent == (5..<15).map(String.init))
    }
}

@Suite struct SavedStateTests {
    private func state(_ report: FetchReport?, _ login: LoginGuard.State = .open, account: Bool = true,
                       _ scenario: DemoScenario = .normal) -> SavedState {
        SavedState(hasAccount: account, usage: scenario.usage, status: FetchStatus(report: report),
                   loginState: login, now: scenario.now)
    }

    @Test func 没问题时不提醒() {
        #expect(state(nil).warning == nil)
        #expect(state(FetchReport(step: .consumption, cause: .ok)).warning == nil)
        #expect(state(FetchReport(step: .login, cause: .badStatus), account: false).warning == nil)
    }

    @Test func 出问题时说清楚下一步做什么() throws {
        let rejected = FetchReport(step: .login, cause: .badStatus, statusCode: 401)
        #expect(try #require(state(rejected, .needsPassword).warning).contains("重新输入密码"))
        let code = state(FetchReport(step: .login, cause: .codeRequired), .needsCode)
        #expect(try #require(code.warning).contains("验证码"))
        #expect(code.needsLoginPage)
        // 流量还读得到时，「刷新」照常能用。
        #expect(!state(FetchReport(step: .consumption, cause: .ok), .needsCode).needsLoginPage)
        let timeout = FetchReport(step: .login, cause: .noResponse)
        #expect(try #require(state(timeout, .needsTap).warning).contains("点「刷新」"))
        let blocked = try #require(state(FetchReport(step: .login, cause: .blocked, statusCode: 403), .needsTap).warning)
        #expect(blocked.contains("防护系统") && blocked.contains("点「刷新」"))
        let offline = FetchReport(step: .consumption, cause: .offline)
        #expect(try #require(state(offline).warning).contains("没有连上网"))
        #expect(try #require(state(offline, .open, .empty).warning).hasPrefix("还没读到数据"))
    }

    @Test func 小组件没数据时的提示() {
        #expect(state(nil, account: false, .empty).widgetMessage.contains("登录"))
        #expect(state(FetchReport(step: .login, cause: .badStatus), .open, .empty).widgetMessage.contains("原因"))
        #expect(state(nil, .open, .empty).widgetMessage.contains("刷新"))
    }

    @Test func 读不到钥匙串时不会当成没登录() async throws {
        let vault = MemoryVault(someone, token: "t")
        let store = temporaryStore()
        try store.saveUsage(DemoScenario.normal.usage)
        vault.error = VaultError(code: -25308)
        let loaded = SavedState.load(vault: vault, store: store, now: DemoScenario.normal.now)
        #expect(loaded.hasAccount)
        #expect(loaded.summary?.isStale == true)
        #expect(loaded.report?.systemCode == -25308)
    }

    @Test func 共享存储坏了时说明原因() {
        let loaded = SavedState.load(vault: MemoryVault(someone), store: SharedStore(storage: BrokenStorage()), now: at(1, 14))
        #expect(loaded.report?.cause == .deviceStorage)
        #expect(loaded.warning != nil)
    }
}

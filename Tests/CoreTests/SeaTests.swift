import Foundation
import Testing
@testable import MyDataUsageCore

@Suite struct WaterSurfaceTests {
    private func settle(_ target: Double, seconds: Double = 8) -> WaterSurface {
        var water = WaterSurface()
        for _ in 0..<Int(seconds * 60) { water.step(1 / 60, toward: target) }
        return water
    }

    @Test func 手机往哪边歪_水就往哪边流() {
        #expect(WaterSurface.levelAngle(gravityX: 0, gravityY: -1) == 0)
        // 手机顺时针歪 20 度：右边变低，水流到右边，右边的水面看上去更高（坐标更小）。
        let tilt = 20 * Double.pi / 180
        let angle = WaterSurface.levelAngle(gravityX: sin(tilt), gravityY: -cos(tilt))
        #expect(angle < -0.3 && angle > -tilt)
        #expect(abs(settle(angle).angle - angle) < 0.01)
        #expect(WaterSurface.levelAngle(gravityX: -sin(tilt), gravityY: -cos(tilt)) == -angle)
    }

    @Test func 平放时水面不乱转_歪得再厉害也有上限() {
        #expect(WaterSurface.levelAngle(gravityX: 0.05, gravityY: 0.02) == 0)
        #expect(abs(WaterSurface.levelAngle(gravityX: 1, gravityY: 0)) <= WaterSurface.steepest)
    }

    @Test func 会晃过头再停下来() {
        var water = WaterSurface(), farthest = 0.0
        for _ in 0..<480 {
            water.step(1 / 60, toward: 0.3)
            farthest = max(farthest, water.angle)
        }
        #expect(farthest > 0.36)
        #expect(abs(water.angle - 0.3) < 0.01)
        #expect(abs(water.spin) < 0.02)
    }

    private let degree = Double.pi / 180

    @Test func 往后仰水漫上来_往前倾水退下去() {
        #expect(abs(WaterSurface.leanAngle(gravityX: 0, gravityY: -1, gravityZ: 0)) < 0.001)
        #expect(abs(WaterSurface.leanAngle(gravityX: 0, gravityY: 0, gravityZ: -1) - 90 * degree) < 0.001)

        for (change, isUp) in [(30.0, true), (-30.0, false)] {
            var water = WaterSurface()
            for _ in 0..<60 { water.step(1 / 60, toward: 0, lean: 45 * degree) }
            #expect(abs(water.lift) < 0.001)
            for _ in 0..<60 { water.step(1 / 60, toward: 0, lean: (45 + change) * degree) }
            #expect(isUp ? water.lift > 80 : water.lift < -30)
            // 一直这样拿着，海面会慢慢回到代表流量的高度。
            for _ in 0..<2400 { water.step(1 / 60, toward: 0, lean: (45 + change) * degree) }
            #expect(abs(water.lift) < 3)
        }
    }

    @Test func 水漫上来也不盖住标题() {
        for level in [222.0, 256, 392] {
            #expect(level - WaterSurface.shownLift(WaterSurface.highest, level: level) > 126)
            #expect(WaterSurface.shownLift(-40, level: level) == -40)
        }
        #expect(WaterSurface.shownLift(WaterSurface.highest, level: 256) > 90)
        #expect(WaterSurface.shownLift(100, level: -46) == 100)
    }

    @Test func 手机往上一提_水先往下掉再荡回来() {
        var water = WaterSurface()
        for _ in 0..<9 { water.step(1 / 60, toward: 0, push: 0.4) }
        #expect(water.lift < -3)
        var highest = 0.0
        for _ in 0..<60 {
            water.step(1 / 60, toward: 0)
            highest = max(highest, water.lift)
        }
        #expect(highest > 5)
        for _ in 0..<600 { water.step(1 / 60, toward: 0) }
        #expect(abs(water.lift) < 0.5)
    }

    @Test func 重新打开时_换了拿法水面也不会乱跳() {
        var water = WaterSurface()
        for _ in 0..<60 { water.step(1 / 60, toward: 0, lean: 0) }
        water.forgetUsualLean()
        for _ in 0..<60 { water.step(1 / 60, toward: 0, lean: 80 * degree) }
        #expect(abs(water.lift) < 0.001)
    }

    @Test func 点一下会起波纹_过一会儿平静下来() {
        var water = settle(0)
        water.splash(at: 0.5)
        for _ in 0..<6 { water.step(1 / 60, toward: 0) }
        #expect(water.ripples.contains { abs($0) > 4 })
        for _ in 0..<900 { water.step(1 / 60, toward: 0) }
        #expect(water.ripples.allSatisfy { abs($0) < 1 })
    }

    @Test func 卡顿或乱摇也不会坏() {
        var water = WaterSurface()
        for i in 0..<2000 {
            water.step(i % 7 == 0 ? 30 : 1 / 120, toward: i % 2 == 0 ? 0.56 : -0.56,
                       lean: i % 3 == 0 ? -1.5 : 1.5, push: i % 4 < 2 ? 9 : -9)
            if i % 5 == 0 { water.splash(at: Double(i % 11) / 10, strength: 900) }
        }
        #expect(water.ripples.allSatisfy { $0.isFinite && abs($0) <= 60 })
        #expect(water.lift >= WaterSurface.lowest && water.lift <= WaterSurface.highest)
        let before = water
        water.step(0, toward: 0)
        water.step(-1, toward: 0)
        #expect(water == before)
    }
}

@Suite struct OceanWavesTests {
    private let ocean = OceanWaves()

    @Test func 每次都是同一片海() {
        #expect(ocean.waves == OceanWaves().waves)
        #expect(ocean.waves.count == OceanWaves.count)
        #expect(ocean.waves != OceanWaves(seed: 1).waves)
    }

    @Test func 能无缝拼接_浪高合理() {
        #expect(ocean.waves.allSatisfy { $0.across == $0.across.rounded() && $0.along == $0.along.rounded() })
        #expect(ocean.waves.allSatisfy { abs($0.across) + abs($0.along) > 0 })
        // 一张图有 256 格，最短的浪也要画得出来。
        #expect(ocean.waves.allSatisfy { max(abs($0.across), abs($0.along)) < 64 })
        // 所有浪都叠在一起，也不会高过屏幕。
        let highest = ocean.waves.reduce(0) { $0 + $1.height }
        #expect(highest > 0.05 && highest < 0.2)
    }

    @Test func 开一整天也不会坏() {
        for seconds in [0, 1, 86_400, 10_000_000.0] {
            #expect(ocean.table(at: seconds).allSatisfy { abs($0.w) < 6.3 && $0.z > 0 })
        }
        #expect(ocean.table(at: 1) != ocean.table(at: 2))
    }
}

@Suite struct DetailsTests {
    private func details(_ demo: DemoScenario) throws -> UsageDetails {
        try #require(UsageSummary(usage: demo.usage, lastFetchFailed: false, now: demo.now, clock: madrid)).details
    }

    @Test func 重置日期那一页() throws {
        let d = try details(.normal)
        #expect(d.dayOfMonth == 14 && d.daysInMonth == 31)
        #expect(d.resetDay == "2月1日")
        // 2027 年 1 月 1 日是周五，前面空四格。
        #expect(d.leadingBlanks == 4)
        #expect(d.busiestDay == "1月14日")
        #expect(d.missingDays == 7)
        #expect(abs(d.averageMB! / 1024 - 1.3) < 0.1)
    }

    @Test func 今天那一页() throws {
        let d = try details(.normal)
        #expect(abs(d.todayMB! / 1024 - 2.76) < 0.01)
        #expect(abs(d.yesterdayMB! - 900) < 1)
        // 今天开始时有 83.16 GB，平均分给 18 天。
        #expect(abs(d.todayAllowanceMB! / 1024 - 83.16 / 18) < 0.01)
        #expect(abs(d.todayFraction! - 0.597) < 0.01)
        #expect(d.todayLine.count == 7)
        #expect(d.todayLine.last!.x > 0.98)
        #expect(d.todayLine.last!.megabytes == d.todayMB)
    }

    @Test func 估算每天用多少会怎样() throws {
        let d = try details(.normal)
        let none = d.forecast(perDayMB: 0)
        #expect(none.emptyDay == nil && none.leftMB == d.remainingMB)
        let fine = d.forecast(perDayMB: 2 * 1024)
        #expect(fine.emptyDay == nil && fine.end.x == 1)
        #expect(abs(fine.leftMB / 1024 - (80.4 - 2 * 17.01)) < 0.1)
        let much = d.forecast(perDayMB: 10 * 1024)
        #expect(much.emptyDay == "1月23日" && much.leftMB == 0)
        #expect(much.end.x < 1 && much.end.megabytes == 0)
        #expect(d.forecast(perDayMB: 1_000_000).emptyDay == "1月15日" || d.forecast(perDayMB: 1_000_000).emptyDay == "1月14日")
        #expect(d.remainingLine.first == .init(x: 0, megabytes: 100 * 1024))
        #expect(zip(d.remainingLine, d.remainingLine.dropFirst()).allSatisfy { $0.x <= $1.x })
    }

    @Test func 数据是上个月的_不估算() throws {
        let usage = UsageData(reading: reading(50000, at(1, 31, 23)), history: history([(50000, at(1, 31, 23))]))
        let d = try #require(UsageSummary(usage: usage, lastFetchFailed: false, now: at(2, 1, 9), clock: madrid)).details
        #expect(d.todayMB == nil && d.todayAllowanceMB == nil && d.todayFraction == nil)
        #expect(d.remainingLine.isEmpty && d.averageMB == nil && d.busiestDay == nil)
        #expect(d.yesterdayMB == 0)
    }

    @Test func 今天的曲线只留今天的_清零后重新开始() {
        let h = history([(100, at(1, 14, 9)), (300, at(1, 14, 12)), (500, at(1, 15, 9)), (900, at(1, 15, 20))])
        #expect(h.todayPoints?.map(\.usedMB) == [200, 600])
        let reset = history([(19000, at(1, 31, 20)), (20000, at(2, 1, 0, 20)), (50, at(2, 1, 9)), (80, at(2, 1, 10))])
        #expect(reset.todayPoints?.map(\.usedMB) == [50, 80])
    }

    @Test func 几份画在同一根条上() throws {
        let s = try #require(UsageSummary(usage: DemoScenario.normal.usage, lastFetchFailed: false,
                                          now: DemoScenario.normal.now, clock: madrid))
        #expect(s.parts.map { ($0.share * 1000).rounded() } == [104, 700])
        #expect(s.parts.map(\.remaining) == ["10.4 GB", "70.0 GB"])
        #expect(s.monthBars.filter(\.isFuture).count == 17)
        #expect(s.outlook?.short == "够用到月底")
        #expect(UsageSummary.Outlook.runsOut(" 1月31日 ").short == "约1月31日用完")
    }
}

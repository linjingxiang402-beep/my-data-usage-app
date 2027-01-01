#if DEBUG
import Foundation

/// 模拟数据，只给自动测试和截图用。
/// 装到手机上的正式版不包含这个文件的内容，所以不可能把假数据当成真的显示。
enum DemoScenario: String, CaseIterable {
    case normal, low, stale, failed, empty

    private static let calendar = BillingCalendar()

    private static func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }

    var now: Date {
        switch self {
        case .normal, .empty: return Self.date(14, 23, 40)
        case .low: return Self.date(29, 9, 20)
        case .stale: return Self.date(15, 8, 30)
        case .failed: return Self.date(14, 23, 40)
        }
    }

    static let codeDestinations = [
        CodeDestination(kind: .sms, reference: "default", tail: "000"),
        CodeDestination(kind: .email, reference: "default"),
    ]

    var usage: UsageData {
        var usage = UsageData()
        guard self != .empty else { return usage }

        func read(_ day: Int, _ hour: Int, _ minute: Int, usedGB: Double) {
            let carried = min(usedGB, 30)
            let parts = UsageParts(carried: .init(totalMB: 30 * 1024, usedMB: carried * 1024),
                                   plan: .init(totalMB: 70 * 1024, usedMB: (usedGB - carried) * 1024))
            let reading = UsageReading(totalMB: 100 * 1024, usedMB: usedGB * 1024,
                                       takenAt: Self.date(day, hour, minute), parts: parts)
            usage.reading = reading
            usage.history.record(reading, calendar: Self.calendar)
        }

        // 前两个月的总用量。
        for (month, usedGB) in [(-1, 62.3), (0, 88.1)] {
            usage.history.record(UsageReading(totalMB: 100 * 1024, usedMB: usedGB * 1024, takenAt: Self.calendar.calendar.date(
                from: DateComponents(year: 2026, month: 12 + month, day: 20, hour: 22))!), calendar: Self.calendar)
        }

        if self == .low {
            for day in 24...28 {
                read(day, 23, 30, usedGB: 94.73 - Double(28 - day) * 2.5)
            }
            read(29, 9, 20, usedGB: 94.73)
            return usage
        }
        let megabyte = 1.0 / 1024
        read(7, 23, 30, usedGB: 9.0)
        read(8, 23, 30, usedGB: 9.0 + 900 * megabyte)
        read(9, 23, 30, usedGB: 10.56 + 900 * megabyte)
        read(10, 23, 30, usedGB: 12.81 + 900 * megabyte)
        read(11, 23, 30, usedGB: 12.81 + 1800 * megabyte)
        // 12 号没有记录。
        read(13, 0, 10, usedGB: 16.84 - 900 * megabyte)
        read(13, 23, 30, usedGB: 16.84)
        for (hour, usedGB) in [(8, 16.9), (11, 17.15), (14, 17.3), (17, 17.9), (20, 18.1)] {
            read(14, hour, 20, usedGB: usedGB)
        }
        read(14, 23, 10, usedGB: 18.4)
        if self == .normal || self == .failed {
            read(14, 23, 40, usedGB: 19.6)
        }
        return usage
    }

    var status: FetchStatus {
        switch self {
        case .normal, .low:
            return FetchStatus(lastAttemptAt: now, report: FetchReport(
                step: .consumption, cause: .ok, statusCode: 200,
                receivedFields: ["bundles", "bundles[].data", "dataConsumeAll", "dataConsumeRoamingRlah", "dataFlat"]))
        case .stale:
            return FetchStatus(lastAttemptAt: now, report: FetchReport(
                step: .consumption, cause: .offline, systemCode: -1009))
        case .failed:
            return FetchStatus(lastAttemptAt: now, report: FetchReport(
                step: .consumption, cause: .unexpectedFields, statusCode: 200,
                missingFields: ["dataFlat"], receivedFields: ["dataConsumeAll", "dataTotal"]))
        case .empty:
            return FetchStatus()
        }
    }
}
#endif

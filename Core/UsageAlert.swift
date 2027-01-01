import Foundation

/// 流量提醒的开关，和已经发过哪些。
struct AlertSettings: Codable, Equatable, Sendable {
    var isOn = false
    /// 刚打开开关时，由小组件先发一条，用户就知道提醒发得出来。
    var needsTrial = false
    /// 已经发过的，免得每次刷新都再发一遍。
    private(set) var sent: [String] = []

    mutating func turn(on: Bool) {
        isOn = on
        needsTrial = on
    }

    mutating func markSent(_ alert: UsageAlert) {
        if alert == .trial {
            needsTrial = false
        } else {
            sent = Array((sent + [alert.id]).suffix(10))
        }
    }

    /// 没发出去，下次再发。
    mutating func markUnsent(_ alert: UsageAlert) {
        if alert == .trial {
            needsTrial = true
        } else {
            sent.removeAll { $0 == alert.id }
        }
    }

    mutating func forgetSent() { sent = [] }
}

/// 该给用户发的流量提醒。
struct UsageAlert: Equatable, Sendable {
    /// 同一件事只提醒一次：「快用完」每月一次，「今天用得多」每天一次。
    let id: String
    let title: String
    let body: String

    /// 今天用掉的超过平均每天可用的几倍，才算用得特别多。
    static let heavyFactor = 2.0
    /// 用得再快，不到 1 GB 也不提醒。
    static let heavyMinimumMB = 1024.0

    static let trial = UsageAlert(id: "trial", title: "流量提醒已打开", body: "快用完时，会像这样通知你。")

    static func due(_ usage: UsageData, settings: AlertSettings, fromWidget: Bool = false, now: Date,
                    calendar: BillingCalendar = BillingCalendar()) -> [UsageAlert] {
        guard settings.isOn else { return [] }
        let trial = fromWidget && settings.needsTrial ? [trial] : []
        return trial + aboutUsage(usage, now: now, calendar: calendar).filter { !settings.sent.contains($0.id) }
    }

    private static func aboutUsage(_ usage: UsageData, now: Date, calendar: BillingCalendar) -> [UsageAlert] {
        let today = calendar.dayKey(now)
        // 只看今天刚读到的数据。旧数据，或者月初还没重置的数字，提醒了反而会误导。
        guard let summary = UsageSummary(usage: usage, lastFetchFailed: false, now: now, calendar: calendar),
              !summary.isStale, !summary.isFromEarlierMonth, let reading = usage.reading else { return [] }

        var alerts: [UsageAlert] = []
        if summary.isLow {
            alerts.append(UsageAlert(id: "low-\(today.prefix(7))", title: "流量快用完了",
                                     body: "本月还剩 \(summary.remaining.text)，离重置还有 \(summary.daysUntilReset) 天。"))
        }
        if let used = usage.history[today]?.usedMB {
            let allowance = (reading.remainingMB + used) / Double(summary.daysUntilReset)
            if used >= heavyMinimumMB, used >= allowance * heavyFactor {
                alerts.append(UsageAlert(id: "heavy-\(today)", title: "今天流量用得有点多",
                                         body: "今天已经用了 \(summary.today)，平均每天可用 \(DataAmount(megabytes: allowance).text)。"))
            }
        }
        return alerts
    }
}

extension RefreshService {
    /// 把该发的提醒发出去。App 和小组件每次刷新后都会调用，同一件事只发一次。
    func sendDueAlerts(fromWidget: Bool, send: (UsageAlert) async throws -> Void) async {
        guard let settings = try? store.loadAlerts(), let usage = try? store.loadUsage() else { return }
        for alert in UsageAlert.due(usage, settings: settings, fromWidget: fromWidget, now: now(), calendar: calendar) {
            do {
                // 先记下来再发。记不下来就不发，免得每半小时重复一遍。
                try store.changeAlerts { $0.markSent(alert) }
            } catch {
                return
            }
            do {
                try await send(alert)
            } catch {
                try? store.changeAlerts { $0.markUnsent(alert) }
            }
        }
    }
}

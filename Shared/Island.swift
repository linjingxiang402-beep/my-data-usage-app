import ActivityKit
import Foundation

/// 灵动岛和锁屏上那一条。
struct UsageActivity: ActivityAttributes {
    typealias ContentState = IslandContent

    let startedAt: Date
}

/// 管灵动岛什么时候出现、更新和收起。只在 App 的程序里用，小组件里不能用。
@MainActor
enum Island {
    private static let key = "island"

    /// 开关，默认打开。
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// iPhone 的设置里有没有允许「实时活动」。
    static var isAllowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// 没有就新开一个，有就更新。App 在后台时系统只许更新，不许新开。
    static func show(_ state: SavedState, sky: SeaSky, now: Date = Date()) async {
        guard isOn, state.hasAccount, let summary = state.summary else { return await hide() }
        let content = ActivityContent(state: IslandContent(summary, sky: sky), staleDate: nil)
        let all = Activity<UsageActivity>.activities
        let running = all.first { $0.activityState == .active || $0.activityState == .stale }

        if let running, !IslandClock.shouldRestart(startedAt: running.attributes.startedAt, now: now) {
            await running.update(content)
            await end(all.filter { $0.id != running.id })
        } else if let new = try? Activity.request(attributes: UsageActivity(startedAt: now), content: content) {
            // 先开新的再关旧的，开不了的话旧的还在。
            await end(all.filter { $0.id != new.id })
        } else {
            await running?.update(content)
        }
    }

    static func hide() async { await end(Activity<UsageActivity>.activities) }

    private static func end(_ activities: [Activity<UsageActivity>]) async {
        for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}

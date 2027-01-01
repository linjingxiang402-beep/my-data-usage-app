import BackgroundTasks
import SwiftUI
import UserNotifications
import WidgetKit

@main
struct MyDataUsageApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = ForegroundAlerts.shared
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run()
        }
    }
}

/// App 正开着时也照样显示通知，不然系统会直接吞掉。
final class ForegroundAlerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ForegroundAlerts()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

/// 打开提醒以后，App 不在前台时也偶尔看一次。什么时候运行由 iOS 决定。
enum BackgroundRefresh {
    /// 和 Info.plist 里写的一样。
    static let identifier = "refresh-usage"

    static func schedule() {
        guard (try? AppEnvironment.makeService().store.loadAlerts().isOn) == true else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func run() async {
        schedule()
        let service = AppEnvironment.makeService()
        let outcome = await RefreshCoordinator.shared.refresh(service, .automatic)
        await AlertSender.sendDue(service, fromWidget: false)
        if outcome != .skipped { WidgetCenter.shared.reloadAllTimelines() }
    }
}

import Foundation
import UserNotifications

/// 用 iPhone 自己的通知提醒，不经过任何服务器。
enum AlertSender {
    private static var center: UNUserNotificationCenter { .current() }

    /// 第一次会弹出系统的询问框。返回用户同不同意。
    static func askPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func isAllowed() async -> Bool {
        await center.notificationSettings().authorizationStatus == .authorized
    }

    static func sendDue(_ service: RefreshService, fromWidget: Bool) async {
        await service.sendDueAlerts(fromWidget: fromWidget) { alert in
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            // App 和小组件碰巧同时发时，编号一样，只会留下一条。
            try await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
        }
    }
}

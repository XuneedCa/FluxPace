import Foundation
import FlowBlockCore
import UserNotifications

@MainActor
public final class NotificationService {
    private var isSupportedBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public init() {}

    public func requestPermissionIfNeeded() async {
        guard isSupportedBundle else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    public func sendImmediateNotification(title: String, body: String, enabled: Bool) {
        guard enabled, isSupportedBundle else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "flowblock-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    public func scheduleUpcomingReminders(for tasks: [FlowTask], enabled: Bool) {
        guard isSupportedBundle else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard enabled else { return }

        let now = Date()
        for task in tasks where task.status == .scheduled {
            guard let start = task.scheduledStart, start > now.addingTimeInterval(60) else { continue }
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: start)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let content = UNMutableNotificationContent()
            content.title = "开始专注：\(task.title)"
            content.body = "已预留 \(task.calibratedMinutes) 分钟 · 点击菜单栏即可开始计时"
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: "task-\(task.id.uuidString)",
                content: content,
                trigger: trigger
            )
            center.add(request)
        }
    }
}

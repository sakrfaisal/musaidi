import Foundation
import UserNotifications
import MusaidiCore

enum NotificationError: Error, LocalizedError, Equatable {
    case denied, capacity
    var errorDescription: String? {
        switch self {
        case .denied: return "فعّل إشعارات مساعدي من الإعدادات، ثم اضغط إتمام الحفظ. لم يكتمل حفظ التذكير."
        case .capacity: return "وصلت إلى حد 60 تذكيرًا مجدولًا. أكمل أو احذف تذكيرًا ثم أعد المحاولة."
        }
    }
}

@MainActor final class NotificationService: NSObject, ReminderScheduling, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    override init() { super.init(); center.delegate = self }

    func schedule(id: UUID, title: String, due: Date) async throws {
        guard due > Date() else { throw InputError.invalidDate }
        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            settings = await center.notificationSettings()
        }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            throw NotificationError.denied
        }
        let requests = await center.pendingNotificationRequests()
        let identifier = id.uuidString
        guard requests.contains(where: { $0.identifier == identifier }) || requests.count < 60 else {
            throw NotificationError.capacity
        }
        let content = UNMutableNotificationContent()
        content.title = "مساعدي · تذكير"; content.body = title; content.sound = .default
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: due)
        components.calendar = calendar; components.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        guard let fireDate = trigger.nextTriggerDate(), fireDate > Date() else { throw InputError.invalidDate }
        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    func cancel(id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
        center.removeDeliveredNotifications(withIdentifiers: [id.uuidString])
    }

    func reconcile(keeping ids: Set<UUID>) async {
        let keep = Set(ids.map(\.uuidString))
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !keep.contains($0) })
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}

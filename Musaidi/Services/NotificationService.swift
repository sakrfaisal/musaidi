import AlarmKit
import Foundation
import UserNotifications
import MusaidiCore
import SwiftUI

enum NotificationError: Error, LocalizedError, Equatable {
    case denied, capacity, alarmDenied, alarmCapacity, alarmUnavailable
    var errorDescription: String? {
        switch self {
        case .denied: return "فعّل إشعارات مساعدي من الإعدادات، ثم اضغط إتمام الحفظ. لم يكتمل حفظ التذكير."
        case .capacity: return "وصلت إلى حد 60 تذكيرًا مجدولًا. أكمل أو احذف تذكيرًا ثم أعد المحاولة."
        case .alarmDenied: return "لم يُمنح إذن المنبّهات. فعّله من إعدادات مساعدي ثم أعد المحاولة."
        case .alarmCapacity: return "وصل النظام إلى حد المنبّهات المسموح. ألغِ منبّهًا ثم أعد المحاولة."
        case .alarmUnavailable: return "ميزة المنبّهات تتطلب نظام iOS 26 أو أحدث."
        }
    }
}

public enum NotificationResponseAction: Equatable, Sendable {
    case complete(UUID)
    case snooze(UUID)
    case open(UUID)
}

protocol NotificationCenterManaging: AnyObject {
    var delegate: (any UNUserNotificationCenterDelegate)? { get set }
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func pendingNotificationRequests() async -> [UNNotificationRequest]
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
    func removeAllDeliveredNotifications()
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>)
}

extension UNUserNotificationCenter: NotificationCenterManaging {
    func authorizationStatus() async -> UNAuthorizationStatus {
        await notificationSettings().authorizationStatus
    }
}

@MainActor final class NotificationService: NSObject, ReminderScheduling, UNUserNotificationCenterDelegate {
    public static let reminderCategoryIdentifier = "MusaidiReminderCategory"
    public static let completeActionIdentifier = "COMPLETE_ACTION"
    public static let snoozeActionIdentifier = "SNOOZE_ACTION"

    private let center: any NotificationCenterManaging
    var onResponse: (@MainActor (NotificationResponseAction) async -> Void)?

    init(center: (any NotificationCenterManaging)? = nil) {
        let chosenCenter = center ?? UNUserNotificationCenter.current()
        self.center = chosenCenter
        super.init()
        chosenCenter.delegate = self
        registerCategories()
    }

    private func registerCategories() {
        let completeAction = UNNotificationAction(
            identifier: Self.completeActionIdentifier,
            title: "إتمام",
            options: []
        )
        let snoozeAction = UNNotificationAction(
            identifier: Self.snoozeActionIdentifier,
            title: "تأجيل ساعة",
            options: []
        )
        let reminderCategory = UNNotificationCategory(
            identifier: Self.reminderCategoryIdentifier,
            actions: [completeAction, snoozeAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([reminderCategory])
    }

    func schedule(id: UUID, title: String, due: Date, alertType: AlertType) async throws {
        guard due > Date() else { throw InputError.invalidDate }
        if alertType == .alarm {
            if #available(iOS 26.0, *) {
                try await scheduleAlarm(id: id, title: title, due: due)
                center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
                return
            } else {
                throw NotificationError.alarmUnavailable
            }
        }
        if #available(iOS 26.0, *) {
            cancelAlarm(id: id)
        }
        try await scheduleNotification(id: id, title: title, due: due)
    }

    func schedule(id: UUID, title: String, due: Date) async throws {
        try await schedule(id: id, title: title, due: due, alertType: .notification)
    }

    private func scheduleNotification(id: UUID, title: String, due: Date) async throws {
        center.removeAllDeliveredNotifications()
        var status = await center.authorizationStatus()
        if status == .notDetermined {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            status = await center.authorizationStatus()
        }
        guard status == .authorized || status == .provisional else {
            throw NotificationError.denied
        }
        let requests = await center.pendingNotificationRequests()
        let identifier = id.uuidString
        guard requests.contains(where: { $0.identifier == identifier }) || requests.count < 60 else {
            throw NotificationError.capacity
        }
        let content = UNMutableNotificationContent()
        content.title = "مساعدي · تذكير"
        content.body = title
        content.sound = .default
        content.categoryIdentifier = Self.reminderCategoryIdentifier
        content.userInfo = ["id": identifier]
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
        if #available(iOS 26.0, *) {
            cancelAlarm(id: id)
        }
    }

    func reconcile(keeping ids: Set<UUID>) async {
        center.removeAllDeliveredNotifications()
        let keep = Set(ids.map(\.uuidString))
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !keep.contains($0) })
    }

    @discardableResult
    func handleAction(identifier: String, actionIdentifier: String) async -> NotificationResponseAction? {
        guard let id = UUID(uuidString: identifier) else { return nil }
        let action: NotificationResponseAction
        switch actionIdentifier {
        case Self.completeActionIdentifier:
            action = .complete(id)
        case Self.snoozeActionIdentifier:
            action = .snooze(id)
        case UNNotificationDefaultActionIdentifier:
            action = .open(id)
        default:
            return nil
        }
        await onResponse?(action)
        return action
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionIdentifier = response.actionIdentifier
        let itemIdentifier = response.notification.request.identifier
        Task { @MainActor in
            await self.handleAction(identifier: itemIdentifier, actionIdentifier: actionIdentifier)
            completionHandler()
        }
    }
}

// MARK: - AlarmKit Integration

@available(iOS 26.0, *)
extension NotificationService {
    func scheduleAlarm(id: UUID, title: String, due: Date) async throws {
        let manager = AlarmManager.shared
        if manager.authorizationState == .notDetermined {
            _ = try await manager.requestAuthorization()
        }
        guard manager.authorizationState == .authorized else {
            throw NotificationError.alarmDenied
        }
        let snooze = AlarmButton(text: "غفوة 5 دقائق", textColor: .white, systemImageName: "zzz")
        let alertTitle = LocalizedStringResource(String.LocalizationValue(title))
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = .init(title: alertTitle, secondaryButton: snooze, secondaryButtonBehavior: .countdown)
        } else {
            alert = .init(title: alertTitle,
                          stopButton: .init(text: "إيقاف", textColor: .white, systemImageName: "stop.circle"),
                          secondaryButton: snooze, secondaryButtonBehavior: .countdown)
        }
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert, countdown: .init(title: "غفوة · مساعدي")),
            metadata: MusaidiAlarmMetadata(title: title), tintColor: Color.blue)
        let configuration = AlarmManager.AlarmConfiguration(
            countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: 300),
            schedule: .fixed(due), attributes: attributes, sound: .default)
        do {
            _ = try await manager.schedule(id: id, configuration: configuration)
        } catch AlarmManager.AlarmError.maximumLimitReached {
            throw NotificationError.alarmCapacity
        }
    }

    func cancelAlarm(id: UUID) {
        let manager = AlarmManager.shared
        if (try? manager.alarms.contains(where: { $0.id == id })) == true {
            try? manager.cancel(id: id)
        }
    }
}

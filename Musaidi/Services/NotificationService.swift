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
    /// Errors the person can resolve from the app's system settings.
    var offersSettings: Bool {
        self == .denied || self == .alarmDenied
    }
}

public enum NotificationResponseAction: Equatable, Sendable {
    case complete(UUID)
    case snooze(UUID)
    case open(UUID)
}

enum PendingAlertAction: Codable, Equatable, Sendable {
    case complete(UUID)
    case snooze(UUID, due: Date)
}

struct QueuedAlertAction: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let action: PendingAlertAction
    var attempts: Int

    init(action: PendingAlertAction) {
        id = UUID()
        self.action = action
        attempts = 0
    }
}

/// Durable queue for actions chosen on a notification. The action survives a busy app
/// or a crash and is applied once, with a stable snooze target.
@MainActor final class AlertActionQueue {
    private let url: URL
    private(set) var actions: [QueuedAlertAction]

    init(url: URL? = nil) {
        let resolved = url ?? Self.defaultURL
        self.url = resolved
        actions = Self.load(from: resolved)
    }

    private static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("alert-actions.json")
    }

    private static func load(from url: URL) -> [QueuedAlertAction] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([QueuedAlertAction].self, from: data)) ?? []
    }

    func enqueue(_ action: PendingAlertAction) {
        actions.append(QueuedAlertAction(action: action))
        save()
    }

    func remove(_ id: UUID) {
        actions.removeAll { $0.id == id }
        save()
    }

    func markAttempt(_ id: UUID) {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        actions[index].attempts += 1
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(actions) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

protocol NotificationCenterManaging: AnyObject {
    var delegate: (any UNUserNotificationCenterDelegate)? { get set }
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func pendingNotificationRequests() async -> [UNNotificationRequest]
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>)
}

extension UNUserNotificationCenter: NotificationCenterManaging {
    func authorizationStatus() async -> UNAuthorizationStatus {
        await notificationSettings().authorizationStatus
    }
}

@MainActor final class NotificationService: NSObject, ReminderScheduling, UNUserNotificationCenterDelegate {
    /// Whether alarms can be scheduled on this device and what the system permission says.
    enum AlarmPermission: Equatable {
        case unsupported, notDetermined, denied, authorized
    }

    static var alarmPermission: AlarmPermission {
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .authorized: return .authorized
            case .denied: return .denied
            case .notDetermined: return .notDetermined
            @unknown default: return .denied
            }
        }
        return .unsupported
    }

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
            try await scheduleNotification(id: id, title: title, due: due)
            // Keep an existing alarm until the notification is safely scheduled.
            cancelAlarm(id: id)
            return
        }
        try await scheduleNotification(id: id, title: title, due: due)
    }

    func schedule(id: UUID, title: String, due: Date) async throws {
        try await schedule(id: id, title: title, due: due, alertType: .notification)
    }

    private func scheduleNotification(id: UUID, title: String, due: Date) async throws {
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

    func inspect(_ reminders: [ReminderExpectation]) async -> [UUID: ReminderAlertState]? {
        let status = await center.authorizationStatus()
        let pending = await center.pendingNotificationRequests()
        var requests: [String: UNNotificationRequest] = [:]
        for request in pending { requests[request.identifier] = request }

        var alarmSchedules: [UUID: (due: Date?, active: Bool)] = [:]
        var alarmsReadable = true
        if #available(iOS 26.0, *) {
            do {
                for alarm in try AlarmManager.shared.alarms {
                    var due: Date?
                    if case .fixed(let date) = alarm.schedule { due = date }
                    let active = alarm.state == .alerting || alarm.state == .countdown
                    alarmSchedules[alarm.id] = (due, active)
                }
            } catch {
                alarmsReadable = false
            }
        }

        var states: [UUID: ReminderAlertState] = [:]
        for reminder in reminders {
            switch reminder.alertType {
            case .notification:
                guard status == .authorized || status == .provisional else {
                    states[reminder.id] = .blocked(.permissionDenied)
                    continue
                }
                guard let request = requests[reminder.id.uuidString] else {
                    states[reminder.id] = .needsRepair(.missing)
                    continue
                }
                if let alarm = alarmSchedules[reminder.id], alarm.active {
                    // Never cancel or replace an alarm that is ringing or snoozing.
                    states[reminder.id] = .unknown
                    continue
                }
                let due = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
                let titleMatches = request.content.body == reminder.title
                let dueMatches = due.map { abs($0.timeIntervalSince(reminder.due)) < 1 } ?? false
                if alarmSchedules[reminder.id] != nil {
                    states[reminder.id] = .needsRepair(.duplicate)
                } else if !titleMatches || !dueMatches {
                    states[reminder.id] = .needsRepair(.outdated)
                } else {
                    states[reminder.id] = .scheduled
                }
            case .alarm:
                guard #available(iOS 26.0, *) else {
                    states[reminder.id] = .blocked(.unsupported)
                    continue
                }
                switch Self.alarmPermission {
                case .denied:
                    states[reminder.id] = .blocked(.alarmPermissionDenied)
                case .notDetermined:
                    states[reminder.id] = .blocked(.alarmPermissionNotDetermined)
                case .unsupported:
                    states[reminder.id] = .blocked(.unsupported)
                case .authorized:
                    guard alarmsReadable else {
                        states[reminder.id] = .unknown
                        continue
                    }
                    guard let alarm = alarmSchedules[reminder.id] else {
                        states[reminder.id] = .needsRepair(.missing)
                        continue
                    }
                    if alarm.active {
                        states[reminder.id] = .scheduled
                    } else if requests[reminder.id.uuidString] != nil {
                        states[reminder.id] = .needsRepair(.duplicate)
                    } else if let due = alarm.due, abs(due.timeIntervalSince(reminder.due)) < 1 {
                        states[reminder.id] = .scheduled
                    } else {
                        states[reminder.id] = .needsRepair(.outdated)
                    }
                }
            }
        }
        return states
    }

    func reconcile(keeping ids: Set<UUID>) async {
        let keep = Set(ids.map(\.uuidString))
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !keep.contains($0) })
        if #available(iOS 26.0, *) {
            // Remove only alarms that clearly belong to no saved reminder.
            // Probe, ringing, and snoozing alarms are never touched.
            do {
                for alarm in try AlarmManager.shared.alarms where !keep.contains(alarm.id.uuidString) {
                    guard alarm.id != AlarmProbeController.alarmID,
                          alarm.state != .alerting,
                          alarm.state != .countdown else { continue }
                    try? AlarmManager.shared.cancel(id: alarm.id)
                }
            } catch {
                // Unreadable state is left untouched until a later reconciliation.
            }
        }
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
            metadata: MusaidiAlarmMetadata(title: title), tintColor: Theme.action)
        let configuration = AlarmManager.AlarmConfiguration(
            countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: 300),
            schedule: .fixed(due), attributes: attributes, sound: .default)
        do {
            _ = try await manager.schedule(id: id, configuration: configuration)
        } catch AlarmManager.AlarmError.maximumLimitReached {
            throw NotificationError.alarmCapacity
        } catch {
            // AlarmKit does not document same-identifier replacement. Verify what exists,
            // cancel only that stale alarm, and retry once. If the retry also fails the
            // caller records a repairable state instead of claiming success.
            guard (try? manager.alarms.contains(where: { $0.id == id })) == true else { throw error }
            try? manager.cancel(id: id)
            do {
                _ = try await manager.schedule(id: id, configuration: configuration)
            } catch AlarmManager.AlarmError.maximumLimitReached {
                throw NotificationError.alarmCapacity
            }
        }
    }

    func cancelAlarm(id: UUID) {
        let manager = AlarmManager.shared
        if (try? manager.alarms.contains(where: { $0.id == id })) == true {
            try? manager.cancel(id: id)
        }
    }
}

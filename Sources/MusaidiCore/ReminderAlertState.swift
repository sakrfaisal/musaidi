import Foundation

/// What the app expects the system to have scheduled for one reminder.
/// Passed to a scheduler so it can compare without rewriting matching requests.
public struct ReminderExpectation: Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let due: Date
    public let alertType: AlertType

    public init(id: UUID, title: String, due: Date, alertType: AlertType) {
        self.id = id
        self.title = title
        self.due = due
        self.alertType = alertType
    }
}

public enum ReminderAlertProblem: Equatable, Sendable {
    case missing
    case outdated
    case duplicate
    case system
}

public enum ReminderAlertBlock: Equatable, Sendable {
    case permissionDenied
    case alarmPermissionDenied
    case alarmPermissionNotDetermined
    case capacity
    case unsupported
}

/// Per-reminder state. `.unknown` means it could not be read and must not be treated as failure.
public enum ReminderAlertState: Equatable, Sendable {
    case scheduled
    case needsRepair(ReminderAlertProblem)
    case blocked(ReminderAlertBlock)
    case unknown
    case completed
    case notApplicable
}

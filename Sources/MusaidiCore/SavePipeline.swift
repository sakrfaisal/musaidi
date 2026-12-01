import Foundation

/// Preparation is durable and idempotent by capture ID. A crash leaves a recoverable prepared item.
@MainActor public protocol ItemRepository: AnyObject {
    func prepare(id: UUID, draft: ItemDraft) throws
    func finish(id: UUID) throws
}

@MainActor public protocol ReminderScheduling: AnyObject {
    func schedule(id: UUID, title: String, due: Date) async throws
    func schedule(id: UUID, title: String, due: Date, alertType: AlertType) async throws
    func cancel(id: UUID)
    func reconcile(keeping ids: Set<UUID>) async
    /// Reads the system state for each expectation. `nil` means inspection is unavailable.
    func inspect(_ reminders: [ReminderExpectation]) async -> [UUID: ReminderAlertState]?
}

public extension ReminderScheduling {
    func schedule(id: UUID, title: String, due: Date, alertType: AlertType) async throws {
        try await schedule(id: id, title: title, due: due)
    }
    func schedule(id: UUID, title: String, due: Date) async throws {
        try await schedule(id: id, title: title, due: due, alertType: .notification)
    }
    func reconcile(keeping ids: Set<UUID>) async {}
    func inspect(_ reminders: [ReminderExpectation]) async -> [UUID: ReminderAlertState]? { nil }
}

@MainActor public enum SavePipeline {
    /// Saves one item.
    ///
    /// New items keep the durable prepare-then-schedule order. Existing items schedule the
    /// replacement first (same identifier), then persist; the old alert is never canceled
    /// before a replacement is known to exist. Content-only edits never touch scheduling.
    public static func save(id: UUID, draft: ItemDraft, projects: [String], now: Date,
                            repository: ItemRepository, scheduler: ReminderScheduling,
                            previous: ItemDraft? = nil, isCompleted: Bool = false) async throws {
        try ProposalValidator.validateForSave(draft, projects: projects, now: now,
                                              allowPastReminderDue: isCompleted)

        guard let previous else {
            try repository.prepare(id: id, draft: draft)
            // A brand-new reminder has no prior alert, so it can be scheduled directly.
            // Notes and completed items only need stale-alert cleanup.
            do {
                if !isCompleted, draft.kind == .reminder, let due = draft.due {
                    try await scheduler.schedule(id: id, title: draft.title, due: due, alertType: draft.alertType)
                } else {
                    scheduler.cancel(id: id)
                }
                try repository.finish(id: id)
            } catch {
                scheduler.cancel(id: id)
                throw error
            }
            return
        }

        if isCompleted {
            try repository.prepare(id: id, draft: draft)
            try repository.finish(id: id)
            // A completed reminder must not keep or regain an alert.
            scheduler.cancel(id: id)
            return
        }

        let alertChanged = previous.kind != draft.kind
            || previous.due != draft.due
            || previous.title != draft.title
            || previous.alertType != draft.alertType

        guard alertChanged else {
            // Notes, transcript, project, and checklist edits do not re-arm the alert.
            try repository.prepare(id: id, draft: draft)
            try repository.finish(id: id)
            return
        }

        if draft.kind == .reminder, let due = draft.due {
            // Schedule (or replace) before persisting. A failure leaves the old item and alert intact.
            try await scheduler.schedule(id: id, title: draft.title, due: due, alertType: draft.alertType)
            do {
                try repository.prepare(id: id, draft: draft)
                try repository.finish(id: id)
            } catch {
                await restore(previous, id: id, scheduler: scheduler)
                throw error
            }
        } else {
            // Converting to a note: persist first, then remove the old alert.
            try repository.prepare(id: id, draft: draft)
            try repository.finish(id: id)
            scheduler.cancel(id: id)
        }
    }

    private static func restore(_ previous: ItemDraft, id: UUID, scheduler: ReminderScheduling) async {
        if previous.kind == .reminder, let due = previous.due, due > Date() {
            try? await scheduler.schedule(id: id, title: previous.title, due: due, alertType: previous.alertType)
        } else {
            scheduler.cancel(id: id)
        }
    }
}

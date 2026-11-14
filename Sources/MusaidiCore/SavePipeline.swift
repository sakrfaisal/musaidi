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
}

public extension ReminderScheduling {
    func schedule(id: UUID, title: String, due: Date, alertType: AlertType) async throws {
        try await schedule(id: id, title: title, due: due)
    }
    func schedule(id: UUID, title: String, due: Date) async throws {
        try await schedule(id: id, title: title, due: due, alertType: .notification)
    }
    func reconcile(keeping ids: Set<UUID>) async {}
}

@MainActor public enum SavePipeline {
    public static func save(id: UUID, draft: ItemDraft, projects: [String], now: Date,
                            repository: ItemRepository, scheduler: ReminderScheduling) async throws {
        try ProposalValidator.validateForSave(draft, projects: projects, now: now)
        try repository.prepare(id: id, draft: draft)
        // A changed reminder (or conversion to a note) must not leave its old notification behind.
        scheduler.cancel(id: id)
        do {
            if draft.kind == .reminder, let due = draft.due {
                try await scheduler.schedule(id: id, title: draft.title, due: due, alertType: draft.alertType)
            }
            try repository.finish(id: id)
        } catch {
            scheduler.cancel(id: id)
            throw error
        }
    }
}

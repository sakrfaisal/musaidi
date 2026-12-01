import Foundation
import Testing
@testable import MusaidiCore

@Suite @MainActor struct SavePipelineTests {
    enum Failure: Error { case disk, notification }
    final class Trace { var events: [String] = [] }
    final class Repository: ItemRepository {
        let trace: Trace
        var prepared: [UUID: ItemDraft] = [:]
        var ready = Set<UUID>()
        var failPrepare = false
        var failFinish = false
        init(_ trace: Trace) { self.trace = trace }
        func prepare(id: UUID, draft: ItemDraft) throws {
            trace.events.append("prepare")
            if failPrepare { throw Failure.disk }
            prepared[id] = draft; ready.remove(id)
        }
        func finish(id: UUID) throws {
            trace.events.append("finish")
            if failFinish { throw Failure.disk }
            ready.insert(id)
        }
    }
    final class Scheduler: ReminderScheduling {
        let trace: Trace
        var fail = false
        var pending = Set<UUID>()
        init(_ trace: Trace) { self.trace = trace }
        func schedule(id: UUID, title: String, due: Date) async throws {
            trace.events.append("schedule")
            if fail { throw Failure.notification }
            pending.insert(id)
        }
        func cancel(id: UUID) { trace.events.append("cancel"); pending.remove(id) }
    }
    private func draft(kind: ItemKind = .reminder) -> ItemDraft {
        ItemDraft(transcript: "نص", kind: kind, title: "عنوان", project: nil,
                  due: kind == .reminder ? Date().addingTimeInterval(3600) : nil)
    }
    @Test func testSuccessRequiresDurablePrepareThenScheduleThenFinish() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        try await SavePipeline.save(id: id, draft: draft(), projects: [], now: Date(), repository: repository, scheduler: scheduler)
        #expect(trace.events == ["prepare", "schedule", "finish"])
        #expect(repository.ready.contains(id)); #expect(scheduler.pending.contains(id))
    }
    @Test func testDeniedNotificationNeverReportsSuccessAndRetryDoesNotDuplicate() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        scheduler.fail = true
        do { try await SavePipeline.save(id: id, draft: draft(), projects: [], now: Date(), repository: repository, scheduler: scheduler); Issue.record("Expected failure") }
        catch { #expect(repository.ready.isEmpty); #expect(scheduler.pending.isEmpty) }
        scheduler.fail = false
        try await SavePipeline.save(id: id, draft: draft(), projects: [], now: Date(), repository: repository, scheduler: scheduler)
        #expect(repository.prepared.count == 1); #expect(repository.ready.count == 1)
    }
    @Test func testFinalDiskFailureCancelsNotificationAndKeepsPreparedRecordRecoverable() async {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        repository.failFinish = true
        do { try await SavePipeline.save(id: id, draft: draft(), projects: [], now: Date(), repository: repository, scheduler: scheduler); Issue.record("Expected failure") }
        catch {
            #expect(repository.prepared[id] != nil); #expect(repository.ready.isEmpty)
            #expect(scheduler.pending.isEmpty); #expect(trace.events.last == "cancel")
        }
    }
    @Test func testPrepareFailureNeverTouchesExistingNotification() async {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        repository.failPrepare = true; scheduler.pending.insert(id)
        do { try await SavePipeline.save(id: id, draft: draft(), projects: [], now: Date(), repository: repository, scheduler: scheduler); Issue.record("Expected failure") }
        catch { #expect(trace.events == ["prepare"]); #expect(scheduler.pending.contains(id)) }
    }
    @Test func testConvertingReminderToNoteCancelsOldNotification() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        scheduler.pending.insert(id)
        try await SavePipeline.save(id: id, draft: draft(kind: .note), projects: [], now: Date(), repository: repository, scheduler: scheduler)
        #expect(trace.events == ["prepare", "cancel", "finish"]); #expect(scheduler.pending.isEmpty)
    }

    @Test func testCompletedReminderEditNeverRearmsEvenWithPastDueDate() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        let pastDue = Date().addingTimeInterval(-3600)
        let completedDraft = ItemDraft(transcript: "نص", kind: .reminder, title: "عنوان معدل",
                                       project: nil, due: pastDue)
        try await SavePipeline.save(id: id, draft: completedDraft, projects: [], now: Date(),
                                    repository: repository, scheduler: scheduler, isCompleted: true)
        #expect(trace.events == ["prepare", "cancel", "finish"])
        #expect(repository.ready.contains(id))
        #expect(!scheduler.pending.contains(id))
    }

    @Test func testExistingReminderSchedulesReplacementBeforePersisting() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        let previous = draft()
        var edited = previous
        edited.title = "عنوان جديد"
        try await SavePipeline.save(id: id, draft: edited, projects: [], now: Date(),
                                    repository: repository, scheduler: scheduler, previous: previous)
        #expect(trace.events == ["schedule", "prepare", "finish"])
        #expect(repository.ready.contains(id))
        #expect(scheduler.pending.contains(id))
    }

    @Test func testContentOnlyEditDoesNotTouchScheduling() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        let previous = draft(kind: .note)
        var edited = previous
        edited.notes = "ملاحظات جديدة"
        try await SavePipeline.save(id: id, draft: edited, projects: [], now: Date(),
                                    repository: repository, scheduler: scheduler, previous: previous)
        #expect(trace.events == ["prepare", "finish"])
        #expect(repository.ready.contains(id))
    }

    @Test func testFailedReplacementLeavesOldAlertAndOldDraft() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        let previous = draft()
        var edited = previous
        edited.title = "عنوان جديد"
        scheduler.fail = true
        do {
            try await SavePipeline.save(id: id, draft: edited, projects: [], now: Date(),
                                        repository: repository, scheduler: scheduler, previous: previous)
            Issue.record("Expected failure")
        } catch {
            #expect(trace.events == ["schedule"])
            #expect(repository.prepared.isEmpty)
            #expect(repository.ready.isEmpty)
            #expect(!scheduler.pending.contains(id))
        }
    }

    @Test func testPersistFailureAfterReplacementRestoresOldAlert() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        let previous = draft()
        var edited = previous
        edited.title = "عنوان جديد"
        repository.failFinish = true
        do {
            try await SavePipeline.save(id: id, draft: edited, projects: [], now: Date(),
                                        repository: repository, scheduler: scheduler, previous: previous)
            Issue.record("Expected failure")
        } catch {
            #expect(trace.events == ["schedule", "prepare", "finish", "schedule"])
            #expect(repository.prepared[id]?.title == edited.title)
            #expect(scheduler.pending.contains(id))
        }
    }

    @Test func testExistingReminderConvertedToNotePersistsThenCancels() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        let previous = draft()
        let edited = draft(kind: .note)
        try await SavePipeline.save(id: id, draft: edited, projects: [], now: Date(),
                                    repository: repository, scheduler: scheduler, previous: previous)
        #expect(trace.events == ["prepare", "finish", "cancel"])
        #expect(!scheduler.pending.contains(id))
    }

    @Test func testExistingCompletedReminderDoesNotSchedule() async throws {
        let trace = Trace(); let repository = Repository(trace); let scheduler = Scheduler(trace); let id = UUID()
        let previous = draft()
        var edited = previous
        edited.title = "عنوان معدل"
        scheduler.pending.insert(id)
        try await SavePipeline.save(id: id, draft: edited, projects: [], now: Date(),
                                    repository: repository, scheduler: scheduler, previous: previous,
                                    isCompleted: true)
        #expect(trace.events == ["prepare", "finish", "cancel"])
        #expect(!scheduler.pending.contains(id))
    }
}

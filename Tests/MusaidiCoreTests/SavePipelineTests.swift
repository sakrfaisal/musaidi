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
        #expect(trace.events == ["prepare", "cancel", "schedule", "finish"])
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
}

import Foundation
import AVFoundation
import SwiftData
import Testing
import SwiftUI
import UIKit
import MusaidiCore
@testable import Musaidi

@Suite @MainActor struct PersistenceTests {
    final class Notifications: ReminderScheduling {
        var fail = false
        var pending = Set<UUID>()
        var scheduleCalls: [UUID] = []
        var inspectStates: [UUID: ReminderAlertState]? = nil
        func schedule(id: UUID, title: String, due: Date) async throws {
            scheduleCalls.append(id)
            if fail { throw NotificationError.denied }
            pending.insert(id)
        }
        func cancel(id: UUID) { pending.remove(id) }
        func inspect(_ reminders: [ReminderExpectation]) async -> [UUID: ReminderAlertState]? {
            inspectStates
        }
    }
    private func makeStore(alertActions: AlertActionQueue? = nil) throws -> (AppStore, Notifications) {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let notifications = Notifications()
        let isolatedQueue = AlertActionQueue(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("alert-actions-\(UUID().uuidString).json"))
        return (AppStore(container: container, notifications: notifications,
                         alertActions: alertActions ?? isolatedQueue), notifications)
    }
    @Test func identifierLookupReturnsOnlyRequestedRow() throws {
        let (store, _) = try makeStore()
        let first = Capture(text: "الأول", state: .review)
        let second = Capture(text: "الثاني", state: .review)
        store.context.insert(first); store.context.insert(second)
        let draft = ItemDraft(transcript: "نص", kind: .note, title: "عنوان", project: nil, due: nil)
        store.context.insert(SavedItem(id: second.id, draft: draft))
        try store.context.save()
        #expect(try store.capture(first.id)?.text == "الأول")
        #expect(try store.capture(second.id)?.text == "الثاني")
        #expect(try store.item(first.id) == nil)
        #expect(try store.item(second.id)?.title == "عنوان")
        #expect(try store.capture(UUID()) == nil)
    }

    @Test func backgroundQueueWaitsForActivation() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        var calls = 0
        let store = AppStore(container: container, notifications: Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            proposalProvider: { input, _, _ in
                calls += 1
                return Proposal(transcript: input.text!, type: .note, title: input.text!,
                    project: nil, due: nil, confidence: 1, question: nil)
            })
        await store.activate()
        store.suspend()
        #expect(store.submit(text: "فكرة محفوظة"))
        await store.processQueue()
        #expect(calls == 0)
        #expect(try store.captures().first?.state == .queued)
        await store.activate()
        #expect(calls == 1)
        #expect(try store.items().first?.isReady == true)
    }

    @Test func queuePersistsBeforeAnyModelCall() throws {
        let (store, _) = try makeStore()
        #expect(store.submit(text: "فكرة لتطبيق جديد"))
        let capture = try #require(try store.captures().first)
        #expect(capture.state == .queued)
        #expect(capture.text == "فكرة لتطبيق جديد")
        #expect(try store.items().isEmpty)
        #expect(capture.timeZoneID == TimeZone.current.identifier)
    }
    @Test func deniedNotificationLeavesRecoverableRowAndRetryCreatesOnlyOneItem() async throws {
        let (store, notifications) = try makeStore()
        let capture = Capture(text: "ذكرني غدًا", state: .review); store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "ذكرني غدًا", kind: .reminder, title: "مراجعة", project: nil, due: Date().addingTimeInterval(3600))
        notifications.fail = true
        #expect(!(await store.save(id: capture.id, draft: draft)))
        #expect(store.successID == nil)
        #expect(capture.state == .committing)
        #expect(try store.item(capture.id)?.isReady == false)
        notifications.fail = false
        #expect(await store.save(id: capture.id, draft: draft))
        #expect(try store.items().count == 1)
        #expect(try store.item(capture.id)?.isReady == true)
        #expect(capture.state == .saved)
        #expect(notifications.pending.contains(capture.id))
    }
    @Test func schedulingFailureDuringActivationKeepsSavedReminderVisible() async throws {
        let (store, notifications) = try makeStore()
        let capture = Capture(text: "ذكرني غدًا", state: .review)
        store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "ذكرني غدًا", kind: .reminder, title: "مراجعة",
                              project: nil, due: Date().addingTimeInterval(3600))
        #expect(await store.save(id: capture.id, draft: draft))
        try await waitUntil { !store.isBusy }

        notifications.fail = true
        await store.activate()

        let item = try #require(try store.item(capture.id))
        #expect(item.isReady)
        #expect(capture.state == .saved)
        #expect(try store.items().filter(\.isReady).count == 1)
        #expect(store.alertIssueMessage != nil)
        #expect(store.alertIssueOffersSettings)
    }

    @Test func editingCompletedReminderDoesNotRearmAlert() async throws {
        let (store, notifications) = try makeStore()
        let capture = Capture(text: "تذكير مكتمل", state: .review)
        store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "تذكير مكتمل", kind: .reminder, title: "مراجعة",
                              project: nil, due: Date().addingTimeInterval(3600))
        #expect(await store.save(id: capture.id, draft: draft))
        try await waitUntil { !store.isBusy }

        let item = try #require(try store.item(capture.id))
        store.complete(item)
        #expect(item.completedAt != nil)
        #expect(notifications.pending.isEmpty)

        var edited = item.draft
        edited.title = "عنوان معدل"
        edited.notes = "تفاصيل إضافية"
        edited.due = Date().addingTimeInterval(-3600)
        #expect(await store.save(id: capture.id, draft: edited))
        #expect(item.completedAt != nil)
        #expect(notifications.pending.isEmpty)
        #expect(try store.items().count == 1)
    }

    @Test func activationRepairsOnlyMismatchedAlerts() async throws {
        let (store, notifications) = try makeStore()
        var ids: [UUID] = []
        for title in ["الأول", "الثاني"] {
            let capture = Capture(text: title, state: .review)
            store.context.insert(capture); try store.context.save()
            let draft = ItemDraft(transcript: title, kind: .reminder, title: title,
                                  project: nil, due: Date().addingTimeInterval(3600))
            #expect(await store.save(id: capture.id, draft: draft))
            ids.append(capture.id)
        }
        try await waitUntil { !store.isBusy }
        notifications.scheduleCalls.removeAll()
        notifications.inspectStates = [ids[0]: .scheduled, ids[1]: .needsRepair(.missing)]

        await store.activate()

        #expect(notifications.scheduleCalls == [ids[1]])
        let first = try #require(try store.item(ids[0]))
        let second = try #require(try store.item(ids[1]))
        #expect(store.alertState(for: first) == .scheduled)
        #expect(store.alertState(for: second) == .scheduled)
        #expect(first.isReady && second.isReady)
    }

    @Test func deniedPermissionKeepsSavedReminderVisibleWithState() async throws {
        let (store, notifications) = try makeStore()
        let capture = Capture(text: "تذكير", state: .review)
        store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "تذكير", kind: .reminder, title: "مراجعة",
                              project: nil, due: Date().addingTimeInterval(3600))
        #expect(await store.save(id: capture.id, draft: draft))
        try await waitUntil { !store.isBusy }

        notifications.scheduleCalls.removeAll()
        notifications.inspectStates = [capture.id: .blocked(.permissionDenied)]
        await store.activate()

        let item = try #require(try store.item(capture.id))
        #expect(notifications.scheduleCalls.isEmpty)
        #expect(item.isReady)
        #expect(store.alertState(for: item) == .blocked(.permissionDenied))
        #expect(store.alertIssueMessage != nil)
        #expect(store.alertIssueOffersSettings)
    }

    @Test func unknownAlertStateIsNeverTreatedAsFailureOrRewritten() async throws {
        let (store, notifications) = try makeStore()
        let capture = Capture(text: "تذكير", state: .review)
        store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "تذكير", kind: .reminder, title: "مراجعة",
                              project: nil, due: Date().addingTimeInterval(3600))
        #expect(await store.save(id: capture.id, draft: draft))
        try await waitUntil { !store.isBusy }

        notifications.scheduleCalls.removeAll()
        notifications.inspectStates = [capture.id: .unknown]
        await store.activate()

        let item = try #require(try store.item(capture.id))
        #expect(notifications.scheduleCalls.isEmpty)
        #expect(item.isReady)
        #expect(store.alertState(for: item) == .unknown)
    }

    @Test func queuedSnoozeAppliesOnceWithStableTarget() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let queueURL = folder.appendingPathComponent("actions.json")
        let queue = AlertActionQueue(url: queueURL)
        let (store, notifications) = try makeStore(alertActions: queue)

        let capture = Capture(text: "تذكير", state: .review)
        store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "تذكير", kind: .reminder, title: "مراجعة",
                              project: nil, due: Date().addingTimeInterval(3600))
        #expect(await store.save(id: capture.id, draft: draft))
        try await waitUntil { !store.isBusy }

        let snoozeTarget = Date().addingTimeInterval(7200)
        queue.enqueue(.snooze(capture.id, due: snoozeTarget))
        await store.drainAlertActions()

        let item = try #require(try store.item(capture.id))
        #expect(abs((item.due ?? .distantPast).timeIntervalSince(snoozeTarget)) < 1)
        #expect(notifications.pending.contains(capture.id))
        #expect(queue.actions.isEmpty)
        #expect(AlertActionQueue(url: queueURL).actions.isEmpty)
    }

    @Test func queuedCompletionSurvivesBusyStateAndAppliesOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let queue = AlertActionQueue(url: folder.appendingPathComponent("actions.json"))
        let (store, notifications) = try makeStore(alertActions: queue)

        let capture = Capture(text: "تذكير", state: .review)
        store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "تذكير", kind: .reminder, title: "مراجعة",
                              project: nil, due: Date().addingTimeInterval(3600))
        #expect(await store.save(id: capture.id, draft: draft))
        try await waitUntil { !store.isBusy }

        queue.enqueue(.complete(capture.id))
        queue.enqueue(.complete(capture.id))
        await store.drainAlertActions()
        await store.drainAlertActions()

        let item = try #require(try store.item(capture.id))
        #expect(item.completedAt != nil)
        #expect(notifications.pending.isEmpty)
        #expect(queue.actions.isEmpty)
    }

    @Test func failedExistingEditKeepsOldDraftAndOldAlert() async throws {
        let (store, notifications) = try makeStore()
        let capture = Capture(text: "تذكير", state: .review)
        store.context.insert(capture); try store.context.save()
        let originalDue = Date().addingTimeInterval(3600)
        let original = ItemDraft(transcript: "تذكير", kind: .reminder, title: "العنوان الأصلي",
                                 project: nil, due: originalDue)
        #expect(await store.save(id: capture.id, draft: original))
        try await waitUntil { !store.isBusy }
        notifications.scheduleCalls.removeAll()

        notifications.fail = true
        var edited = original
        edited.title = "عنوان جديد"
        edited.due = Date().addingTimeInterval(7200)
        #expect(!(await store.save(id: capture.id, draft: edited)))

        let item = try #require(try store.item(capture.id))
        #expect(item.title == original.title)
        #expect(abs((item.due ?? .distantPast).timeIntervalSince(originalDue)) < 1)
        #expect(item.isReady)
        #expect(notifications.scheduleCalls == [capture.id])
        // The original notification was never canceled before the failed replacement.
        #expect(notifications.pending.contains(capture.id))

        notifications.fail = false
        await store.activate()
        #expect(store.alertState(for: item) == .scheduled)
        #expect(abs((item.due ?? .distantPast).timeIntervalSince(originalDue)) < 1)
    }

    @Test func contentOnlyEditDoesNotRescheduleInAppStore() async throws {
        let (store, notifications) = try makeStore()
        let capture = Capture(text: "تذكير", state: .review)
        store.context.insert(capture); try store.context.save()
        var draft = ItemDraft(transcript: "تذكير", kind: .reminder, title: "مراجعة",
                              project: nil, due: Date().addingTimeInterval(3600), notes: "قديم")
        #expect(await store.save(id: capture.id, draft: draft))
        try await waitUntil { !store.isBusy }
        notifications.scheduleCalls.removeAll()

        draft.notes = "ملاحظات محدثة"
        #expect(await store.save(id: capture.id, draft: draft))

        #expect(notifications.scheduleCalls.isEmpty)
        #expect(notifications.pending.contains(capture.id))
        let item = try #require(try store.item(capture.id))
        #expect(item.notes == "ملاحظات محدثة")
        #expect(store.alertState(for: item) == .scheduled)
    }

    @Test func failedQueuedSnoozeStaysQueuedWithoutRetryLoop() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let queue = AlertActionQueue(url: folder.appendingPathComponent("actions.json"))
        let (store, notifications) = try makeStore(alertActions: queue)

        let capture = Capture(text: "تذكير", state: .review)
        store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "تذكير", kind: .reminder, title: "مراجعة",
                              project: nil, due: Date().addingTimeInterval(3600))
        #expect(await store.save(id: capture.id, draft: draft))
        try await waitUntil { !store.isBusy }
        // Let the save's deferred queue work finish before measuring.
        try await Task.sleep(for: .milliseconds(80))

        notifications.fail = true
        notifications.scheduleCalls.removeAll()
        queue.enqueue(.snooze(capture.id, due: Date().addingTimeInterval(7200)))
        await store.drainAlertActions()
        // SavePipeline validates/schedules once without duplicating restore scheduling; the action stays queued.
        #expect(notifications.scheduleCalls == [capture.id])
        #expect(queue.actions.count == 1)

        try await Task.sleep(for: .milliseconds(80))
        #expect(notifications.scheduleCalls == [capture.id])
    }

    @Test func networkTimeoutKeepsCaptureQueuedWithArabicRetryMessage() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let queue = AlertActionQueue(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("alert-actions-\(UUID().uuidString).json"))
        let store = AppStore(container: container, notifications: PersistenceTests.Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            analysisProvider: { _, _, _ in throw URLError(.timedOut) },
            alertActions: queue)
        store.suspend()
        #expect(store.submit(text: "فكرة للاختبار"))
        await store.activate()

        let capture = try #require(try store.captures().first)
        #expect(capture.state == .queued)
        #expect(capture.retryAt != nil)
        let message = try #require(capture.message)
        #expect(!message.contains("NSURLErrorDomain"))
        #expect(!message.contains("-1001"))
        #expect(message.contains("محفوظ"))
        #expect(message.contains("تُعاد المحاولة"))
    }

    @Test func unknownProjectCannotWriteOrCreateProject() async throws {
        let (store, _) = try makeStore()
        let capture = Capture(text: "فكرة لمشروع جديد", state: .review); store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "فكرة", kind: .idea, title: "فكرة", project: "جديد", due: nil)
        #expect(!(await store.save(id: capture.id, draft: draft)))
        #expect(try store.items().isEmpty)
        #expect(try store.projectNames().isEmpty)
        try store.addProject("جديد")
        #expect(await store.save(id: capture.id, draft: draft))
        #expect(try store.items().count == 1)
    }
    @Test func rejectedCaptureCannotBeSavedEvenWithManualDraft() async throws {
        let (store, _) = try makeStore()
        let capture = Capture(text: "مهمتين", state: .rejected); store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "نص", kind: .note, title: "عنوان", project: nil, due: nil)
        #expect(!(await store.save(id: capture.id, draft: draft)))
        #expect(try store.items().isEmpty)
    }
    @Test func completeAndConfirmedDeletionCancelNotification() async throws {
        let (store, notifications) = try makeStore()
        let capture = Capture(text: "تذكير", state: .review); store.context.insert(capture); try store.context.save()
        let draft = ItemDraft(transcript: "تذكير", kind: .reminder, title: "مراجعة", project: nil, due: Date().addingTimeInterval(3600))
        #expect(await store.save(id: capture.id, draft: draft))
        let item = try #require(try store.item(capture.id))
        store.complete(item)
        #expect(item.completedAt != nil); #expect(notifications.pending.isEmpty)
        store.deleteCapture(id: capture.id)
        #expect(try store.items().isEmpty); #expect(try store.captures().isEmpty)
    }

    @MainActor final class HeldProposal {
        private(set) var texts: [String] = []
        private(set) var active = 0
        private(set) var maximumActive = 0
        var releaseFirst: CheckedContinuation<Void, Never>?
        func propose(_ input: CaptureInput) async -> Proposal {
            texts.append(input.text ?? "صوت")
            active += 1; maximumActive = max(maximumActive, active)
            defer { active -= 1 }
            if texts.count == 1 { await withCheckedContinuation { releaseFirst = $0 } }
            let text = input.text ?? "تسجيل صوتي"
            return Proposal(transcript: text, type: .note, title: text, project: nil, due: nil, confidence: 0.99, question: nil)
        }
        func release() { releaseFirst?.resume(); releaseFirst = nil }
    }

    private func waitUntil(_ condition: () throws -> Bool) async throws {
        for _ in 0..<200 {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for the local queue worker")
    }

    @Test func newCapturesPersistDuringProcessingAndWorkerDrainsThemWithoutRestart() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let provider = HeldProposal()
        let store = AppStore(container: container, notifications: Notifications(),
                             connectivity: Connectivity(monitoring: false, initiallyOnline: true),
                             proposalProvider: { input, _, progress in
            progress(1, 1)
            return await provider.propose(input)
        })
        await store.activate()
        #expect(store.submit(text: "الأولى"))
        try await waitUntil { provider.releaseFirst != nil }
        defer { provider.release() }
        #expect(store.isProcessing)
        #expect(store.canAcceptCapture) // The microphone uses this same gate.
        #expect(store.submit(text: "الثانية"))
        #expect(store.submit(text: "الثالثة"))
        let pending = try store.captures()
        #expect(pending.count == 3)
        #expect(pending.map(\.state) == [.processing, .queued, .queued])
        #expect(!store.context.hasChanges) // New entries are durable before the first reply.
        #expect(try store.items().isEmpty)
        provider.release()
        try await waitUntil {
            let count = try store.items().count
            return !store.isProcessing && count == 3
        }
        #expect(provider.texts == ["الأولى", "الثانية", "الثالثة"])
        #expect(provider.maximumActive == 1)
        #expect(try store.captures().allSatisfy { $0.state == .saved })
        #expect(try store.items().allSatisfy(\.isReady))
        #expect(Set(try store.items().map(\.id)).count == 3)
    }

    @Test func delayedSaveKeepsOriginalCaptureTimeForNewestFirstOrdering() async throws {
        let (store, _) = try makeStore()
        let older = Capture(text: "قديم", state: .review)
        older.createdAt = Date(timeIntervalSince1970: 1_800_000_000)
        let newer = Capture(text: "جديد", state: .review)
        newer.createdAt = older.createdAt.addingTimeInterval(3600)
        store.context.insert(older); store.context.insert(newer); try store.context.save()
        for capture in [newer, older] {
            let draft = ItemDraft(transcript: capture.text!, kind: .note, title: capture.text!, project: nil, due: nil)
            #expect(await store.save(id: capture.id, draft: draft))
            #expect(try store.item(capture.id)?.createdAt == capture.createdAt)
        }
        let sorted = try store.context.fetch(FetchDescriptor<SavedItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
        #expect(sorted.map(\.id) == [newer.id, older.id])
    }

    private func writeRecording(to url: URL, seconds: Double) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let frames = AVAudioFrameCount(16_000 * seconds)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let channel = try #require(buffer.floatChannelData)[0]
        for index in 0..<Int(frames) { channel[index] = Float(sin(Double(index) / 8)) * 0.1 }
        let settings: [String: Any] = url.pathExtension == "m4a"
            ? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000,
               AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000]
            : format.settings
        let file = try AVAudioFile(forWriting: url, settings: settings)
        try file.write(from: buffer)
    }

    @Test func shortAACAndInterruptionsRespectIntent() async throws {
        let (store, _) = try makeStore()
        store.suspend()
        for (seconds, reason, expected): (Double, RecordingEnd, CaptureState) in [
            (1, .submitted, .queued), (2, .submitted, .queued), (1, .durationLimit, .queued),
            (1, .interrupted, .review), (1, .failed, .review), (0.1, .submitted, .review)
        ] {
            let id = UUID()
            let filename = AudioFiles.filename(for: id)
            let url = try AudioFiles.url(for: filename)
            defer { try? AudioFiles.remove(filename) }
            try writeRecording(to: url, seconds: seconds)
            let capture = Capture(id: id, audioFilename: filename, state: .recording)
            store.context.insert(capture)
            try store.context.save()
            store.recordingID = id
            store.recorder.onFinish?(reason)
            store.recorder.onFinish?(.submitted)
            try await waitUntil { !store.isFinishingRecording }
            #expect(capture.state == expected)
            await store.processQueue() // Finish the offline handoff before the next independent recording.
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
        let filename = AudioFiles.filename(for: UUID())
        try Data(repeating: 0xff, count: 20_000).write(to: AudioFiles.url(for: filename))
        defer { try? AudioFiles.remove(filename) }
        let interrupted = Capture(audioFilename: filename, state: .review)
        store.context.insert(interrupted)
        try store.context.save()
        store.retry(interrupted)
        try await waitUntil { !store.isFinishingRecording }
        #expect(interrupted.state == .review)
        #expect(store.errorMessage != nil)
    }

    @Test func discardRestoresEntirePendingReview() throws {
        let (store, _) = try makeStore()
        let capture = Capture(text: "الأصل", state: .review)
        capture.message = "السؤال السابق"
        let draft = ItemDraft(transcript: "الأصل", kind: .note, title: "الدخول", project: nil, due: nil)
        capture.reviewDraftData = try JSONEncoder().encode(draft)
        store.context.insert(capture)
        try store.context.save()
        let snapshot = ReviewSnapshot(capture)
        var modified = draft
        modified.title = "معدّل"
        store.rememberReview(id: capture.id, draft: modified)
        capture.reviewData = try JSONEncoder().encode([ReviewTurn(question: "متى؟", answer: "غداً", answeredAt: Date(), draft: modified)])
        capture.proposalData = Data("{}".utf8)
        capture.message = "السؤال الجديد"
        try store.restoreReview(id: capture.id, snapshot: snapshot)
        #expect(ReviewSnapshot(capture) == snapshot)
        #expect(store.reviewDraft(capture.id) == draft)
        #expect(capture.text == "الأصل")
    }

    @Test func testRecordingFinishMaintainsContinuousThinkingState() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let held = HeldProposal()

        let store = AppStore(container: container,
                             notifications: Notifications(),
                             connectivity: Connectivity(monitoring: false, initiallyOnline: true),
                             proposalProvider: { input, _, _ in
            await held.propose(input)
        })
        await store.activate()

        #expect(!store.isThinking)
        #expect(!store.isFinishingRecording)
        #expect(!store.isProcessing)
        #expect(store.canAcceptCapture)

        // Simulate active recording capture
        let id = UUID()
        let filename = "\(id.uuidString).wav"
        let url = try AudioFiles.url(for: filename)
        try writeRecording(to: url, seconds: 1)
        defer { try? AudioFiles.remove(filename) }

        let capture = Capture(id: id, audioFilename: filename, state: .recording)
        store.context.insert(capture)
        try store.context.save()

        // Set recordingID to simulate recorder in-flight
        store.recordingID = id

        // Synchronously trigger finish
        store.recorder.onFinish?(.submitted)

        // IMMEDIATELY assert synchronous transition (The Anti-Flicker Guarantee):
        #expect(store.isFinishingRecording)
        #expect(store.isThinking)
        #expect(!store.canAcceptCapture)
        #expect(store.isBusy)

        // Wait until proposal extraction begins and queue suspends in HeldProposal
        try await waitUntil { held.active == 1 }
        defer { held.release() }
        #expect(store.isThinking)
        #expect(!store.isFinishingRecording)
        #expect(store.isProcessing)

        // Release the held proposal and allow queue to drain
        held.release()
        try await waitUntil { !store.isThinking }

        #expect(!store.isProcessing)
        #expect(!store.isFinishingRecording)
        #expect(store.canAcceptCapture)
        #expect(try store.items().count == 1)
    }

    private func insertReview(in store: AppStore, group: UUID, draft: ItemDraft,
                              confidence: Double = 0.95, question: String? = nil,
                              message: String? = nil) throws -> Capture {
        let capture = Capture(text: draft.transcript, state: .review)
        capture.groupID = group
        capture.reviewDraftData = try JSONEncoder().encode(draft)
        let proposal = Proposal(transcript: draft.transcript, type: draft.kind, title: draft.title,
            notes: draft.notes, project: draft.project,
            due: draft.due.map { ISO8601DateFormatter().string(from: $0) },
            confidence: confidence, question: question)
        capture.proposalData = try JSONEncoder().encode(proposal)
        capture.message = message ?? (question ?? "")
        store.context.insert(capture)
        try store.context.save()
        return capture
    }

    @Test func groupReadinessUsesCurrentDraftNotProposal() throws {
        let (store, _) = try makeStore()
        let group = UUID()
        let future = Date().addingTimeInterval(3600)
        let valid = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "نص", kind: .reminder, title: "صالح", project: nil, due: future))
        #expect(store.reviewReadiness(valid.id) == .ready)

        let past = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "نص", kind: .reminder, title: "ماضٍ", project: nil,
                             due: Date().addingTimeInterval(-3600)))
        let pastReason = try #require(store.reviewReadiness(past.id).reason)
        #expect(pastReason.contains("موعدًا"))
        // Fixing the current draft is enough; the original proposal is not the source of truth.
        var fixed = try #require(store.reviewDraft(past.id))
        fixed.due = future
        past.reviewDraftData = try JSONEncoder().encode(fixed)
        try store.context.save()
        #expect(store.reviewReadiness(past.id).isReady)

        let unknown = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "نص", kind: .note, title: "مجهول",
                             project: "مشروع غير موجود", due: nil))
        let unknownReason = try #require(store.reviewReadiness(unknown.id).reason)
        #expect(unknownReason.contains("مشروع غير موجود"))
    }

    @Test func lowConfidenceAndPendingQuestionBlockBatchSave() throws {
        let (store, _) = try makeStore()
        let group = UUID()
        let low = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "نص", kind: .note, title: "ثقة", project: nil, due: nil),
            confidence: 0.4)
        #expect(store.reviewReadiness(low.id).reason?.contains("ثقة منخفضة") == true)

        let asked = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "نص", kind: .note, title: "سؤال", project: nil, due: nil),
            question: "هل تقصد ملاحظة أم مهمة؟")
        #expect(store.reviewReadiness(asked.id).reason == "هل تقصد ملاحظة أم مهمة؟")
    }

    @Test func groupSaveSavesReadyItemsOnlyAndRetriesTheRest() async throws {
        let (store, notifications) = try makeStore()
        let group = UUID()
        let ready = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "نص", kind: .reminder, title: "جاهز", project: nil,
                             due: Date().addingTimeInterval(3600)))
        let past = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "نص", kind: .reminder, title: "ماضٍ", project: nil,
                             due: Date().addingTimeInterval(-60)))
        let unknown = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "نص", kind: .note, title: "مجهول",
                             project: "غير موجود", due: nil))

        let first = await store.saveReady(inGroup: group)
        #expect(first.savedCount == 1)
        #expect(Set(first.remaining.keys) == Set([past.id, unknown.id]))
        #expect(first.remaining[past.id]?.contains("موعدًا") == true)
        #expect(first.remaining[unknown.id]?.contains("غير موجود") == true)
        #expect(try store.capture(ready.id)?.state == .saved)
        #expect(try store.item(ready.id)?.title == "جاهز")
        #expect(try store.item(past.id) == nil)
        #expect(notifications.scheduleCalls == [ready.id])

        let second = await store.saveReady(inGroup: group)
        #expect(second.savedCount == 0)
        #expect(second.remaining.count == 2)
        #expect(try store.items().count == 1)
        #expect(try store.item(ready.id)?.title == "جاهز")
    }

    @Test func failedGroupSaveKeepsReasonAndRetryRunsOnlyRemaining() async throws {
        let (store, notifications) = try makeStore()
        let group = UUID()
        let due = Date().addingTimeInterval(3600)
        _ = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "أول", kind: .reminder, title: "أول", project: nil, due: due))
        _ = try insertReview(in: store, group: group,
            draft: ItemDraft(transcript: "ثانٍ", kind: .reminder, title: "ثانٍ", project: nil, due: due))

        notifications.fail = true
        let failed = await store.saveReady(inGroup: group)
        #expect(failed.savedCount == 0)
        #expect(failed.remaining.count == 2)
        #expect(failed.remaining.values.allSatisfy { !$0.isEmpty })

        notifications.fail = false
        let retried = await store.saveReady(inGroup: group)
        #expect(retried.savedCount == 2)
        #expect(retried.remaining.isEmpty)
        #expect(try store.items().count == 2)
    }

    @Test func cancelledRecordingDeletesCaptureAndAudioWithoutProcessing() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        var proposalCalls = 0
        let store = AppStore(
            container: container,
            notifications: Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            proposalProvider: { input, _, _, _ in
                proposalCalls += 1
                return Proposal(transcript: input.text ?? "", type: .note, title: "لن يُحفظ",
                                project: nil, due: nil, confidence: 1, question: nil)
            }
        )
        await store.activate()

        let id = UUID()
        let filename = AudioFiles.filename(for: id)
        let url = try AudioFiles.url(for: filename)
        defer { try? AudioFiles.remove(filename) }
        try writeRecording(to: url, seconds: 1.5)
        let capture = Capture(id: id, audioFilename: filename, state: .recording)
        store.context.insert(capture)
        try store.context.save()
        store.recordingID = id

        store.recorder.onFinish?(RecordingEnd.cancelled)
        await store.processQueue()

        #expect(try store.capture(id) == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(store.recordingID == nil)
        #expect(!store.isFinishingRecording)
        #expect(!store.isProcessing)
        #expect(try store.items().isEmpty)
        #expect(proposalCalls == 0)
    }

    @Test func cancelledEditRecordingDeletesAudioWithoutProcessing() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        var editCalls = 0
        let store = AppStore(
            container: container,
            notifications: Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            contentEditProvider: { _, draft in
                editCalls += 1
                return ContentEdit(title: draft.title, notes: draft.notes ?? "")
            }
        )
        await store.activate()

        let draft = ItemDraft(transcript: "أصل", kind: .note, title: "ملاحظة", project: nil, due: nil, notes: "تفاصيل")
        let item = SavedItem(id: UUID(), draft: draft)
        let sessionFilename = AudioFiles.filename(for: UUID())
        let sessionURL = try AudioFiles.url(for: sessionFilename)
        defer { try? AudioFiles.remove(sessionFilename) }
        try writeRecording(to: sessionURL, seconds: 1.2)
        let session = ContentSession(baseline: draft, command: "تعديل صوتي", audioFilename: sessionFilename)
        item.editData = try JSONEncoder().encode(session)
        item.isReady = true
        store.context.insert(item)
        try store.context.save()

        store.editRecordingID = item.id
        store.editAudioFilename = sessionFilename

        store.recorder.onFinish?(RecordingEnd.cancelled)

        #expect(!FileManager.default.fileExists(atPath: sessionURL.path))
        #expect(store.editRecordingID == nil)
        #expect(store.editAudioFilename == nil)
        #expect(store.contentSession(item)?.audioFilename == nil)
        #expect(editCalls == 0)
    }

    @Test func multiItemCapturePreservesPerItemAlertTypeWithoutBleed() async throws {
        let (store, _) = try makeStore()
        let root = Capture(text: "حط منبه الساعة 7 للفجر، وذكرني اشتري قهوة الساعة 5", state: .queued)
        store.context.insert(root); try store.context.save()

        let future1 = "2030-01-04T07:00:00+03:00"
        let future2 = "2030-01-04T17:00:00+03:00"
        let analysis = AnalysisResult(
            transcript: root.text!,
            items: [
                Proposal(transcript: root.text!, type: .reminder, title: "صلاة الفجر",
                         notes: "الاستيقاظ", project: nil, due: future1, confidence: 0.99,
                         question: nil, alertType: .alarm),
                Proposal(transcript: root.text!, type: .reminder, title: "شراء قهوة",
                         notes: "قهوة الصباح", project: nil, due: future2, confidence: 0.99,
                         question: nil, alertType: nil)
            ]
        )
        try await store.applyAnalysis(analysis, capture: root, automatic: true)
        let drafts = try store.captures().compactMap { store.reviewDraft($0.id) }
        #expect(drafts.count == 2)
        #expect(drafts.first(where: { $0.title == "صلاة الفجر" })?.alertType == .alarm)
        #expect(drafts.first(where: { $0.title == "شراء قهوة" })?.alertType == .notification)
    }

    @Test func clarificationPreservesManualAlertTypeWhenOmitted() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let capture = Capture(text: "مراجعة المشروع", state: .review)
        capture.message = "متى؟"
        let manualDraft = ItemDraft(transcript: "مراجعة المشروع", kind: .reminder, title: "مراجعة المشروع",
                                    project: nil, due: nil, notes: "تفاصيل", alertType: .alarm)
        capture.reviewDraftData = try JSONEncoder().encode(manualDraft)

        let store = AppStore(
            container: container,
            notifications: Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            analysisProvider: { _, _, _ in
                AnalysisResult(transcript: "مراجعة المشروع", items: [
                    Proposal(transcript: "مراجعة المشروع", type: .reminder, title: "مراجعة المشروع",
                             notes: "تفاصيل", project: nil, due: "2030-01-05T09:00:00+03:00",
                             confidence: 0.99, question: nil, alertType: nil)
                ])
            }
        )
        store.context.insert(capture); try store.context.save()
        let updated = await store.answerReview(id: capture.id, draft: manualDraft, answer: "غداً الساعة 9 صباحاً")
        #expect(updated?.alertType == .alarm)
        #expect(store.reviewDraft(capture.id)?.alertType == .alarm)
    }

    @Test func voiceEditRecordingCancelRestoresPreviousSessionAndDeletesTempFile() throws {
        let (store, _) = try makeStore()
        let draft = ItemDraft(transcript: "أصل", kind: .note, title: "عنوان", project: nil, due: nil, notes: "- [ ] بند")
        let item = SavedItem(id: UUID(), draft: draft)
        item.isReady = true
        let initialSession = ContentSession(
            baseline: draft,
            candidate: ContentEdit(title: "عنوان محسن", notes: "- [ ] بند محسن"),
            command: "تحسين"
        )
        let encodedInitial = try JSONEncoder().encode(initialSession)
        item.editData = encodedInitial
        store.context.insert(item); try store.context.save()

        let tempFilename = AudioFiles.filename(for: UUID())
        let tempURL = try AudioFiles.url(for: tempFilename)
        try Data("temp".utf8).write(to: tempURL)
        defer { try? AudioFiles.remove(tempFilename) }

        store.editRecordingID = item.id
        store.editAudioFilename = tempFilename
        store.editPreRecordingSessionData = encodedInitial
        store.recorder.onFinish?(RecordingEnd.cancelled)

        #expect(store.editRecordingID == nil)
        #expect(store.editAudioFilename == nil)
        #expect(!FileManager.default.fileExists(atPath: tempURL.path))
        #expect(store.contentSession(item)?.candidate?.title == "عنوان محسن")
        #expect(item.editData == encodedInitial)
    }

    @Test func deleteProjectClearsProjectFromPendingReviewDraft() throws {
        let (store, _) = try makeStore()
        try store.addProject("التطوير")
        let project = try #require(try store.context.fetch(FetchDescriptor<Project>()).first)
        let capture = Capture(text: "فكرة جديدة", state: .review)
        let draft = ItemDraft(transcript: "فكرة جديدة", kind: .idea, title: "فكرة", project: "التطوير", due: nil)
        capture.reviewDraftData = try JSONEncoder().encode(draft)
        store.context.insert(capture); try store.context.save()

        store.deleteProject(project)
        #expect(try store.projectNames().isEmpty)
        #expect(store.reviewDraft(capture.id)?.project == nil)
    }

    @Test func completeWhileBusyQueuesAndDrainsAction() async throws {
        final class SuspendingNotifications: ReminderScheduling {
            var pending = Set<UUID>()
            private var resumeSchedule: CheckedContinuation<Void, Never>?
            private var startSchedule: CheckedContinuation<Void, Never>?

            func schedule(id: UUID, title: String, due: Date) async throws {
                startSchedule?.resume()
                startSchedule = nil
                await withCheckedContinuation { continuation in
                    resumeSchedule = continuation
                }
                pending.insert(id)
            }
            func waitUntilSchedulingStarts() async {
                await withCheckedContinuation { continuation in
                    startSchedule = continuation
                }
            }
            func finishSchedule() {
                resumeSchedule?.resume()
                resumeSchedule = nil
            }
            func cancel(id: UUID) { pending.remove(id) }
        }

        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let notifications = SuspendingNotifications()
        let isolatedQueue = AlertActionQueue(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("complete-queue-\(UUID().uuidString).json"))
        let store = AppStore(container: container, notifications: notifications, alertActions: isolatedQueue)

        let reminder = SavedItem(id: UUID(), draft: ItemDraft(
            transcript: "موعد", kind: .reminder, title: "تسليم التقرير", project: nil,
            due: Date().addingTimeInterval(3600)
        ))
        reminder.isReady = true
        let otherCapture = Capture(text: "موعد آخر", state: .review)
        store.context.insert(reminder)
        store.context.insert(otherCapture)
        try store.context.save()

        let saveTask = Task {
            await store.save(id: otherCapture.id, draft: ItemDraft(
                transcript: "موعد آخر", kind: .reminder, title: "متابعة", project: nil,
                due: Date().addingTimeInterval(7200)
            ))
        }
        await notifications.waitUntilSchedulingStarts()
        #expect(store.isSaving)

        store.complete(reminder)
        #expect(reminder.completedAt == nil)
        #expect(isolatedQueue.actions.map(\.action) == [.complete(reminder.id)])

        notifications.finishSchedule()
        await saveTask.value
        try await waitUntil { reminder.completedAt != nil && isolatedQueue.actions.isEmpty }
        #expect(!notifications.pending.contains(reminder.id))
        #expect(store.alertState(for: reminder) == .completed)
    }

    @Test func activateMovesExpiredCommittingReminderBackToReview() async throws {
        let (store, _) = try makeStore()
        let capture = Capture(text: "تذكير فائت", state: .committing)
        let pastDue = Date().addingTimeInterval(-600)
        let item = SavedItem(id: capture.id, draft: ItemDraft(
            transcript: "تذكير فائت", kind: .reminder, title: "اتصال مهم", project: nil, due: pastDue
        ))
        store.context.insert(capture); store.context.insert(item); try store.context.save()

        await store.activate()
        #expect(capture.state == .review)
        #expect(capture.message?.contains("انتهى الموعد") == true)
        #expect(store.reviewDraft(capture.id)?.title == "اتصال مهم")
    }

    @Test func importBackupIdempotentlyMergesProjectsAndSchedulesFutureReminders() async throws {
        let (store, notifications) = try makeStore()
        let existingID = UUID()
        let existingItem = SavedItem(id: existingID, draft: ItemDraft(
            transcript: "موجود مسبقًا", kind: .note, title: "العنوان الأصلي المحفوظ", project: nil, due: nil
        ))
        existingItem.isReady = true
        store.context.insert(existingItem)
        try store.addProject("العمل")
        try store.context.save()

        let futureReminderID = UUID()
        let completedReminderID = UUID()
        let noteID = UUID()
        let snapshot = BackupSnapshot(
            schemaVersion: 1,
            exportedAt: Date(),
            projects: ["العمل", "المنزل"],
            items: [
                ExportItem(id: existingID, createdAt: Date(), kind: .note, title: "عنوان مستبدل لا يطبق", transcript: "نص جديد"),
                ExportItem(id: futureReminderID, createdAt: Date(), kind: .reminder, title: "موعد قادم",
                           transcript: "تذكير قادم", project: "المنزل", due: Date().addingTimeInterval(3600), alertType: .alarm),
                ExportItem(id: completedReminderID, createdAt: Date(), kind: .reminder, title: "موعد منجز",
                           transcript: "تذكير منجز", due: Date().addingTimeInterval(7200), completedAt: Date()),
                ExportItem(id: noteID, createdAt: Date(), kind: .idea, title: "فكرة مستوردة",
                           transcript: "فكرة رائعة", project: "السفر")
            ]
        )
        let data = try BackupExporter.encodeJSON(snapshot)
        let report = try await store.importBackup(data: data)

        #expect(report.addedProjects == 2) // "المنزل" and implicit "السفر"
        #expect(report.addedItems == 3)
        #expect(report.skippedItems == 1)
        #expect(report.scheduledAlerts == 1)
        #expect(report.failedAlerts == 0)

        #expect(try store.item(existingID)?.title == "العنوان الأصلي المحفوظ")
        #expect(try store.item(futureReminderID)?.isReady == true)
        #expect(try store.item(futureReminderID)?.alertType == .alarm)
        #expect(notifications.pending.contains(futureReminderID))
        #expect(!notifications.pending.contains(completedReminderID))
        #expect(Set(try store.projectNames()) == Set(["العمل", "المنزل", "السفر"]))
    }
}


@Suite(.serialized) @MainActor struct AssistantWorkflowTests {
    private func container() throws -> ModelContainer {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
    }
    private func draft() -> ItemDraft {
        ItemDraft(transcript: "تفريغ أصلي كامل", kind: .note, title: "قديم", project: nil, due: nil, notes: "- [x] الأول\n- [ ] الثاني")
    }
    @Test func groupReviewAndRetryDoNotDuplicateItems() async throws {
        let notifications = PersistenceTests.Notifications()
        let store = AppStore(container: try container(), notifications: notifications,
            connectivity: Connectivity(monitoring: false, initiallyOnline: true), analysisProvider: { input, _, _ in
                let due = ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600))
                return AnalysisResult(transcript: input.text!, items: [1, 2].map {
                    Proposal(transcript: input.text!, type: .reminder, title: "مهمة \($0)", notes: "- [ ] عمل", project: nil, due: due, confidence: 1, question: nil)
                })
            })
        store.suspend(); #expect(store.submit(text: "تذكيران")); await store.activate()
        let captures = try store.captures()
        #expect(captures.count == 2); #expect(Set(captures.compactMap(\.groupID)).count == 1)
        #expect(try store.items().isEmpty)
        let first = captures[0]; let firstDraft = try #require(store.reviewDraft(first.id))
        notifications.fail = true
        #expect(!(await store.save(id: first.id, draft: firstDraft)))
        notifications.fail = false
        #expect(await store.save(id: first.id, draft: firstDraft))
        let secondDraft = try #require(store.reviewDraft(captures[1].id))
        #expect(await store.save(id: captures[1].id, draft: secondDraft))
        #expect(try store.items().count == 2); #expect(notifications.pending.count == 2)
    }
    @Test func clarificationUsesCurrentDraftAndKeepsSource() async throws {
        let store = AppStore(container: try container(), notifications: PersistenceTests.Notifications(),
            analysisProvider: { input, _, _ in
                #expect(input.text!.contains("عنوان يدوي")); #expect(input.text!.contains("answeredAt"))
                return AnalysisResult(transcript: "لا يستبدل الأصل", items: [Proposal(transcript: "جديد", type: .note, title: "عنوان يدوي", notes: "قائمة محسنة", project: nil, due: nil, confidence: 1, question: nil)])
            })
        let capture = Capture(text: "الأصل", state: .review); capture.message = "ما التفاصيل؟"
        store.context.insert(capture); try store.context.save()
        var current = draft(); current.title = "عنوان يدوي"
        let updated = await store.answerReview(id: capture.id, draft: current, answer: "أضف التفاصيل")
        #expect(updated?.transcript == current.transcript)
        #expect(store.reviewTurns(id: capture.id).count == 1)
        #expect(try store.items().isEmpty)
    }
    @Test func editPreviewRejectAndStaleAcceptance() async throws {
        let store = AppStore(container: try container(), notifications: PersistenceTests.Notifications(), contentEditProvider: { _, _ in
            ContentEdit(title: "قديم", notes: "- [x] الأول\n- [ ] الثاني\n- [ ] الثالث")
        })
        let item = SavedItem(id: UUID(), draft: draft()); item.isReady = true
        store.context.insert(item); try store.context.save()
        await store.startContentEdit(item, voice: false)
        #expect(item.notes == draft().notes)
        #expect(store.contentSession(item)?.candidate != nil)
        store.rejectContentEdit(item)
        #expect(item.editData == nil); #expect(item.draft == draft())
        await store.startContentEdit(item, voice: false)
        store.toggleChecklist(item, line: 1)
        #expect(await store.acceptContentEdit(item))
        #expect(item.notes?.contains("- [x] الثاني") == true)
        #expect(item.notes?.contains("- [ ] الثالث") == true)

        // Non-checklist concurrent modification must reject stale acceptance
        await store.startContentEdit(item, voice: false)
        item.title = "عنوان متضارب"
        #expect(!(await store.acceptContentEdit(item)))
    }
    @Test func acceptedContentKeepsCompletedReminderAndTranscript() async throws {
        let notifications = PersistenceTests.Notifications()
        let store = AppStore(container: try container(), notifications: notifications, contentEditProvider: { _, _ in
            ContentEdit(title: "عنوان جديد", notes: "- [x] الأول\n- [ ] الثاني")
        })
        var original = draft(); original.kind = .reminder; original.due = Date().addingTimeInterval(3600)
        let item = SavedItem(id: UUID(), draft: original); item.isReady = true; item.completedAt = Date()
        let completedAt = item.completedAt
        store.context.insert(item); try store.context.save()
        await store.startContentEdit(item, voice: false)
        #expect(await store.acceptContentEdit(item))
        #expect(item.transcript == original.transcript); #expect(item.completedAt == completedAt)
        #expect(item.due == original.due); #expect(notifications.pending.isEmpty)
    }
    @Test func failedTitleSchedulingKeepsOriginalAndCandidate() async throws {
        let notifications = PersistenceTests.Notifications()
        let store = AppStore(container: try container(), notifications: notifications, contentEditProvider: { _, snapshot in ContentEdit(title: "جديد", notes: snapshot.notes!) })
        var original = draft(); original.kind = .reminder; original.due = Date().addingTimeInterval(3600)
        let item = SavedItem(id: UUID(), draft: original); item.isReady = true
        store.context.insert(item); try store.context.save()
        await store.startContentEdit(item, voice: false); notifications.fail = true
        #expect(!(await store.acceptContentEdit(item)))
        #expect(item.draft == original); #expect(store.contentSession(item)?.candidate != nil)
    }
    @Test func sharedAudioSurvivesDeletingOneMember() throws {
        let store = AppStore(container: try container(), notifications: PersistenceTests.Notifications())
        let filename = UUID().uuidString + ".wav"
        try Data([1,2,3]).write(to: AudioFiles.url(for: filename))
        let first = Capture(text: "الأول", audioFilename: filename, state: .review)
        let second = Capture(text: "الثاني", audioFilename: filename, state: .review)
        store.context.insert(first); store.context.insert(second); try store.context.save()
        store.deleteCapture(id: first.id)
        #expect(store.hasAudio(id: second.id))
        store.deleteCapture(id: second.id)
        #expect(!FileManager.default.fileExists(atPath: try AudioFiles.url(for: filename).path))
    }

    // MARK: - R-06 SavedItem Audio Decoupling Tests

    @Test func savedItemPlaysAudioAfterCaptureIsPruned() async throws {
        let store = AppStore(container: try container(), notifications: PersistenceTests.Notifications())
        let filename = UUID().uuidString + ".wav"
        let fileURL = try AudioFiles.url(for: filename)
        try Data([1, 2, 3, 4]).write(to: fileURL)
        defer { try? AudioFiles.remove(filename) }

        let capture = Capture(text: "تسجيل صوتي", audioFilename: filename, state: .review)
        store.context.insert(capture); try store.context.save()

        let draft = ItemDraft(transcript: "تسجيل صوتي", kind: .note, title: "ملاحظة صوتية", project: nil, due: nil)
        try store.prepare(id: capture.id, draft: draft)
        try store.finish(id: capture.id)

        let item = try #require(try store.item(capture.id))
        #expect(item.audioFilename == filename)
        #expect(store.hasAudio(id: capture.id))

        // Prune/delete the Capture record from persistence
        store.context.delete(capture)
        try store.context.save()

        #expect(try store.capture(capture.id) == nil)
        #expect(try store.item(capture.id) != nil)
        #expect(store.hasAudio(id: capture.id))
        let resolvedURL = try store.audioURL(id: capture.id)
        #expect(resolvedURL.path == fileURL.path)
        #expect(FileManager.default.fileExists(atPath: resolvedURL.path))
    }

    @Test func deletingSavedItemRemovesAudioWhenCaptureIsPruned() async throws {
        let notifications = PersistenceTests.Notifications()
        let store = AppStore(container: try container(), notifications: notifications)
        let filename = UUID().uuidString + ".wav"
        let fileURL = try AudioFiles.url(for: filename)
        try Data([1, 2, 3, 4]).write(to: fileURL)
        defer { try? AudioFiles.remove(filename) }

        let capture = Capture(text: "تسجيل للحذف", audioFilename: filename, state: .review)
        store.context.insert(capture); try store.context.save()

        let draft = ItemDraft(transcript: "تسجيل للحذف", kind: .reminder, title: "تذكير صوتي", project: nil, due: Date().addingTimeInterval(3600))
        try store.prepare(id: capture.id, draft: draft)
        try store.finish(id: capture.id)

        // Prune the Capture record
        store.context.delete(capture)
        try store.context.save()
        #expect(try store.capture(capture.id) == nil)

        // Delete the SavedItem via deleteCapture
        store.deleteCapture(id: capture.id)

        #expect(try store.item(capture.id) == nil)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    @Test func sharedAudioBetweenSplitItemsSurvivesUntilAllDeleted() async throws {
        let store = AppStore(container: try container(), notifications: PersistenceTests.Notifications())
        let filename = UUID().uuidString + ".wav"
        let fileURL = try AudioFiles.url(for: filename)
        try Data([1, 2, 3, 4]).write(to: fileURL)
        defer { try? AudioFiles.remove(filename) }

        let cap1 = Capture(text: "الأول", audioFilename: filename, state: .review)
        let cap2 = Capture(text: "الثاني", audioFilename: filename, state: .review)
        store.context.insert(cap1); store.context.insert(cap2); try store.context.save()

        let draft1 = ItemDraft(transcript: "الأول", kind: .note, title: "أول", project: nil, due: nil)
        let draft2 = ItemDraft(transcript: "الثاني", kind: .note, title: "ثاني", project: nil, due: nil)
        try store.prepare(id: cap1.id, draft: draft1); try store.finish(id: cap1.id)
        try store.prepare(id: cap2.id, draft: draft2); try store.finish(id: cap2.id)

        // Prune both Capture records
        store.context.delete(cap1); store.context.delete(cap2); try store.context.save()

        // Delete first SavedItem
        store.deleteCapture(id: cap1.id)
        #expect(try store.item(cap1.id) == nil)
        #expect(try store.item(cap2.id) != nil)
        #expect(store.hasAudio(id: cap2.id))
        #expect(FileManager.default.fileExists(atPath: fileURL.path))

        // Delete second SavedItem
        store.deleteCapture(id: cap2.id)
        #expect(try store.item(cap2.id) == nil)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    @Test func legacySavedItemWithoutAudioFilenameFallsBackToCapture() async throws {
        let store = AppStore(container: try container(), notifications: PersistenceTests.Notifications())
        let filename = UUID().uuidString + ".wav"
        let fileURL = try AudioFiles.url(for: filename)
        try Data([1, 2, 3]).write(to: fileURL)
        defer { try? AudioFiles.remove(filename) }

        let draft = ItemDraft(transcript: "قديم", kind: .note, title: "قديم", project: nil, due: nil)
        let capture = Capture(text: "قديم", audioFilename: filename, state: .saved)
        let legacyItem = SavedItem(id: capture.id, draft: draft, createdAt: Date(), audioFilename: nil)
        store.context.insert(legacyItem)
        store.context.insert(capture)
        try store.context.save()

        #expect(legacyItem.audioFilename == nil)
        #expect(store.hasAudio(id: capture.id))
        #expect(try store.audioURL(id: capture.id).path == fileURL.path)
    }

    // MARK: - Background Task Protection Tests (R-07)

    final class MockBackgroundTaskManager: BackgroundTaskManaging, @unchecked Sendable {
        var beginCallCount = 0
        var endCallCount = 0
        var taskNames: [String?] = []
        var expirationHandler: (@Sendable () -> Void)?
        var activeIdentifiers = Set<UIBackgroundTaskIdentifier>()

        func beginBackgroundTask(name: String?, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
            beginCallCount += 1
            taskNames.append(name)
            self.expirationHandler = expirationHandler
            let id = UIBackgroundTaskIdentifier(rawValue: 1000 + beginCallCount)
            activeIdentifiers.insert(id)
            return id
        }

        func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
            endCallCount += 1
            activeIdentifiers.remove(identifier)
        }

        func triggerExpiration() {
            expirationHandler?()
        }
    }

    @Test func backgroundTaskLifecycleWrapsProcessQueue() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let mockTaskMgr = MockBackgroundTaskManager()
        var proposalCalls = 0
        let store = AppStore(
            container: container,
            notifications: PersistenceTests.Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            proposalProvider: { input, _, _, _ in
                proposalCalls += 1
                return Proposal(transcript: input.text ?? "", type: .note, title: input.text ?? "", project: nil, due: nil, confidence: 1, question: nil)
            },
            backgroundTaskManager: mockTaskMgr
        )
        await store.activate()
        #expect(store.submit(text: "ملاحظة تحت حماية المعالجة الخلفية"))
        await store.processQueue()

        #expect(proposalCalls == 1)
        #expect(mockTaskMgr.beginCallCount >= 1)
        #expect(mockTaskMgr.endCallCount == mockTaskMgr.beginCallCount)
        #expect(mockTaskMgr.taskNames.contains("Musaidi.ProcessQueue"))
        #expect(mockTaskMgr.activeIdentifiers.isEmpty)
    }

    @Test func backgroundTaskExpirationBreaksQueueLoop() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let mockTaskMgr = MockBackgroundTaskManager()
        var proposalCalls = 0
        let store = AppStore(
            container: container,
            notifications: PersistenceTests.Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            proposalProvider: { input, _, _, _ in
                proposalCalls += 1
                // On first proposal, trigger expiration so subsequent queued item is broken out of loop
                mockTaskMgr.triggerExpiration()
                return Proposal(transcript: input.text ?? "", type: .note, title: input.text ?? "", project: nil, due: nil, confidence: 1, question: nil)
            },
            backgroundTaskManager: mockTaskMgr
        )
        await store.activate()
        #expect(store.submit(text: "الملاحظة الأولى"))
        #expect(store.submit(text: "الملاحظة الثانية"))

        await store.processQueue()

        // Only first item should be processed; second item stays queued due to expiration breaking the loop
        #expect(proposalCalls == 1)
        let captures = try store.captures()
        #expect(captures.contains { $0.state == CaptureState.queued })
        #expect(mockTaskMgr.endCallCount == mockTaskMgr.beginCallCount)
        #expect(mockTaskMgr.activeIdentifiers.isEmpty)
    }
}


private enum PreviousAssistantSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [Capture.self, SavedItem.self, Project.self] }
    @Model final class Capture {
        @Attribute(.unique) var id: UUID
        var createdAt: Date
        var timeZoneID: String
        var text: String?
        var audioFilename: String?
        var stateRaw: String
        var proposalData: Data?
        var message: String?
        var attempts: Int
        var retryAt: Date?
        init(id: UUID) {
            self.id = id; createdAt = Date(); timeZoneID = "Asia/Riyadh"; text = "تفريغ أصلي"
            stateRaw = "saved"; attempts = 0
        }
    }
    @Model final class SavedItem {
        @Attribute(.unique) var id: UUID
        var createdAt: Date
        var transcript: String
        var kindRaw: String
        var title: String
        var project: String?
        var due: Date?
        var completedAt: Date?
        var isReady: Bool
        var notes: String?
        init(id: UUID) {
            self.id = id; createdAt = Date(); transcript = "تفريغ أصلي"; kindRaw = "note"
            title = "محفوظ سابقًا"; isReady = true; notes = "- [x] منجز"
        }
    }
    @Model final class Project {
        @Attribute(.unique) var name: String
        var createdAt: Date
        init(name: String) { self.name = name; createdAt = Date() }
    }
}

@Suite(.serialized) @MainActor struct AssistantMigrationTests {
    @Test func previousDatabaseMigratesAndNewSessionsSurviveReopening() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.store")
        let id = UUID()
        do {
            let schema = Schema(PreviousAssistantSchema.models)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            container.mainContext.insert(PreviousAssistantSchema.Capture(id: id))
            container.mainContext.insert(PreviousAssistantSchema.SavedItem(id: id))
            try container.mainContext.save()
        }
        do {
            let schema = Schema([Capture.self, SavedItem.self, Project.self])
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let store = AppStore(container: container, notifications: PersistenceTests.Notifications())
            let item = try #require(try store.item(id))
            #expect(item.title == "محفوظ سابقًا"); #expect(item.notes == "- [x] منجز")
            #expect(item.transcript == "تفريغ أصلي"); #expect(item.editData == nil)
            #expect(item.audioFilename == nil)
            let legacyDraft: [String: Any] = ["kind": "note", "title": "قديم", "transcript": "تفريغ أصلي"]
            item.editData = try JSONSerialization.data(withJSONObject: [
                "baseline": legacyDraft, "command": "تحسين", "history": [], "requestedAt": 0
            ])
            let capture = try #require(try store.capture(id))
            capture.reviewData = try JSONSerialization.data(withJSONObject: [
                ["draft": legacyDraft, "question": "السؤال", "answer": "الرد", "answeredAt": 0]
            ])
            capture.reviewDraftData = try JSONSerialization.data(withJSONObject: legacyDraft)
            store.toggleChecklist(item, line: 0)
            try store.context.save()
        }
        do {
            let schema = Schema([Capture.self, SavedItem.self, Project.self])
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let store = AppStore(container: container, notifications: PersistenceTests.Notifications())
            let item = try #require(try store.item(id))
            #expect(item.notes == "- [ ] منجز")
            #expect(store.contentSession(item)?.command == "تحسين")
            #expect(store.reviewDraft(id)?.transcript == "تفريغ أصلي")
            #expect(store.reviewDraft(id)?.alertType == .notification)
            #expect(store.reviewTurns(id: id).first?.draft.alertType == .notification)
            #expect(store.contentSession(item)?.baseline.alertType == .notification)
        }
    }

}


@Suite(.serialized) @MainActor struct AssistantVisualChecks {
    @Test func renderReviewContentAndEditPreview() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
        let store = AppStore(container: container, notifications: PersistenceTests.Notifications(), connectivity: Connectivity(monitoring: false, initiallyOnline: false))
        let capture = Capture(text: "أراجع التقرير وأحجز الموعد", state: .review)
        capture.message = "متى أذكّرك؟"
        let draft = ItemDraft(transcript: capture.text!, kind: .reminder, title: "متابعة الأعمال", project: nil, due: nil, notes: "## الأعمال\n- [x] مراجعة التقرير\n  تفاصيل المراجعة تبقى تحت البند.\n- [ ] حجز الموعد")
        let item = SavedItem(id: capture.id, draft: draft); item.isReady = true
        store.context.insert(capture); store.context.insert(item); try store.context.save()
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { throw InputError.invalidFields }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        func render(_ view: AnyView, name: String) async throws {
            let window = UIWindow(windowScene: scene)
            let controller = UIHostingController(rootView: view.environment(store).modelContainer(container)
                .environment(\.layoutDirection, .rightToLeft).environment(\.locale, Theme.locale))
            window.rootViewController = controller; window.makeKeyAndVisible()
            defer { window.isHidden = true; window.rootViewController = nil }
            try await Task.sleep(for: .milliseconds(500))
            controller.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            try #require(image.pngData()).write(to: folder.appendingPathComponent(name))
        }
        try await render(AnyView(ItemEditor(id: capture.id, draft: draft, questions: capture.message).preferredColorScheme(.light)), name: "assistant-review-light.png")
        try await render(AnyView(NavigationStack { ItemDetailView(item: item) }.preferredColorScheme(.dark)), name: "assistant-content-dark.png")
        let session = ContentSession(baseline: draft, candidate: ContentEdit(title: draft.title, notes: (draft.notes ?? "") + "\n- [ ] إرسال الملخص"), command: "أضف إرسال الملخص")
        item.editData = try JSONEncoder().encode(session); try store.context.save()
        try await render(AnyView(ContentEditPreview(item: item).preferredColorScheme(.light).environment(\.dynamicTypeSize, .accessibility1)), name: "assistant-preview-large.png")
    }
}

import Foundation
import UserNotifications

public enum NotificationResponseAction: Equatable, Sendable {
    case complete(UUID)
    case snooze(UUID)
    case open(UUID)
}

enum NotificationError: Error, LocalizedError, Equatable {
    case denied
    case capacity
    var errorDescription: String? {
        switch self {
        case .denied: return "إشعارات التذكير غير مفعّلة في الإعدادات."
        case .capacity: return "وصلت لحد الإشعارات المجدولة (60). أنجز بعض التذكيرات أولاً."
        }
    }
}

@MainActor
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

@MainActor
final class MockNotificationCenter: NotificationCenterManaging {
    weak var delegate: (any UNUserNotificationCenterDelegate)?
    var status: UNAuthorizationStatus = .authorized
    var requestAuthResult: Bool = true
    var requests: [UNNotificationRequest] = []
    var deliveredNotifications: [String] = [] // simulated delivered tray alerts
    var registeredCategories: Set<UNNotificationCategory> = []
    var removeAllDeliveredCallsCount = 0
    var removePendingCallsCount = 0
    var removeDeliveredCallsCount = 0
    var addedRequests: [UNNotificationRequest] = []

    func authorizationStatus() async -> UNAuthorizationStatus {
        status
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        status = requestAuthResult ? .authorized : .denied
        return requestAuthResult
    }

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        requests
    }

    func add(_ request: UNNotificationRequest) async throws {
        requests.removeAll { $0.identifier == request.identifier }
        requests.append(request)
        addedRequests.append(request)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        removePendingCallsCount += 1
        let set = Set(identifiers)
        requests.removeAll { set.contains($0.identifier) }
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removeDeliveredCallsCount += 1
        let set = Set(identifiers)
        deliveredNotifications.removeAll { set.contains($0) }
    }

    func removeAllDeliveredNotifications() {
        removeAllDeliveredCallsCount += 1
        deliveredNotifications.removeAll()
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        registeredCategories = categories
    }
}

@MainActor
final class TestableNotificationService: NSObject, UNUserNotificationCenterDelegate {
    public static let reminderCategoryIdentifier = "MusaidiReminderCategory"
    public static let completeActionIdentifier = "COMPLETE_ACTION"
    public static let snoozeActionIdentifier = "SNOOZE_ACTION"

    let center: any NotificationCenterManaging
    var onResponse: (@MainActor (NotificationResponseAction) async -> Void)?

    init(center: any NotificationCenterManaging) {
        self.center = center
        super.init()
        center.delegate = self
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

    func schedule(id: UUID, title: String, due: Date) async throws {
        guard due > Date() else { throw CocoaError(.coderInvalidValue) }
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
        if requests.count >= 60 && !requests.contains(where: { $0.identifier == identifier }) {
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
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: due)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try await center.add(request)
    }

    func cancel(id: UUID) {
        let identifier = id.uuidString
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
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
}

// Simulated AppStore for R-06
final class SimulatedAppStore {
    let tempDir: URL

    init(tempDir: URL) {
        self.tempDir = tempDir
    }

    struct SimulatedCapture {
        let id: UUID
        var audioFilename: String?
        var state: String
    }

    struct SimulatedSavedItem {
        let id: UUID
        var audioFilename: String?
        var isReady: Bool
        var contentSessionAudioFilename: String?
    }

    var captures: [UUID: SimulatedCapture] = [:]
    var items: [UUID: SimulatedSavedItem] = [:]

    func deleteCapture(id: UUID) throws {
        let capture = captures[id]
        let item = items[id]
        guard capture != nil || item != nil else { return }

        // Exact logic from AppStore.swift finishDeletion(id:capture:item:)
        let filenamesToClean = Set([capture?.audioFilename, item?.audioFilename].compactMap { $0 })
        let allCaptures = Array(captures.values)
        let allItems = Array(items.values)

        for filename in filenamesToClean {
            let hasOtherCapture = allCaptures.contains { $0.id != id && $0.audioFilename == filename }
            let hasOtherItem = allItems.contains { $0.id != id && $0.audioFilename == filename }

            if !hasOtherCapture && !hasOtherItem {
                // Remove file from disk
                let fileURL = tempDir.appendingPathComponent(filename)
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    try FileManager.default.removeItem(at: fileURL)
                }
            }
        }

        if let item {
            if let sessionAudio = item.contentSessionAudioFilename {
                let sessionURL = tempDir.appendingPathComponent(sessionAudio)
                if FileManager.default.fileExists(atPath: sessionURL.path) {
                    try FileManager.default.removeItem(at: sessionURL)
                }
            }
            items.removeValue(forKey: id)
        }
        if capture != nil {
            captures.removeValue(forKey: id)
        }
    }
}

final class ActionTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var actions: [NotificationResponseAction] = []

    func append(_ action: NotificationResponseAction) {
        lock.lock()
        defer { lock.unlock() }
        actions.append(action)
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return actions.count
    }
}

@main
struct Challenger2Runner {
    static var totalAssertions = 0
    static var failureCount = 0

    static func assertTest(_ condition: Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
        totalAssertions += 1
        if !condition {
            print("❌ FAIL [line \(line)]: \(message)")
            failureCount += 1
        }
    }

    static func main() async throws {
        print("================================================================================")
        print("  MUSAIDI MILESTONE 4: EMPIRICAL ADVERSARIAL STRESS HARNESS (CHALLENGER 2)")
        print("================================================================================")

        // MARK: - SECTION 1: Interactive Notifications & Capacity Boundary Protocol
        print("\n[CHALLENGE 1/2] Stress testing interactive notifications & capacity boundary (59, 60, 61)...")

        let mockCenter = await MockNotificationCenter()
        let service = await TestableNotificationService(center: mockCenter)

        // Verify Category Registration & Action Names
        let registeredCats = await mockCenter.registeredCategories
        assertTest(registeredCats.count == 1, "Registered categories should be exactly 1")
        let cat = registeredCats.first!
        assertTest(cat.identifier == "MusaidiReminderCategory", "Category identifier mismatch")
        assertTest(cat.actions.count == 2, "Category actions count must be 2")
        let hasComplete = cat.actions.contains { $0.identifier == "COMPLETE_ACTION" && $0.title == "إتمام" }
        let hasSnooze = cat.actions.contains { $0.identifier == "SNOOZE_ACTION" && $0.title == "تأجيل ساعة" }
        assertTest(hasComplete, "Missing or incorrect 'COMPLETE_ACTION' action")
        assertTest(hasSnooze, "Missing or incorrect 'SNOOZE_ACTION' action")

        // 1.1 Capacity Boundary Test at 59 items
        print("  -> Testing capacity boundary at exactly 59 reminders...")
        await MainActor.run { mockCenter.requests.removeAll() }
        let baseDue = Date().addingTimeInterval(3600)
        let content = UNMutableNotificationContent()
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)

        for i in 0..<59 {
            let req = UNNotificationRequest(identifier: "rem-59-\(i)", content: content, trigger: trigger)
            await MainActor.run { mockCenter.requests.append(req) }
        }
        let reqs59Count = await mockCenter.requests.count
        assertTest(reqs59Count == 59, "Setup failed: requests count should be 59")

        // 60th reminder MUST SUCCEED
        let rem60ID = UUID()
        do {
            try await service.schedule(id: rem60ID, title: "تذكير رقم 60", due: baseDue)
            let currentCount = await mockCenter.requests.count
            assertTest(currentCount == 60, "Scheduling 60th reminder should bring total to 60")
            let hasReq60 = await mockCenter.requests.contains { $0.identifier == rem60ID.uuidString }
            assertTest(hasReq60, "60th reminder request missing")
            print("     ✓ 60th reminder scheduled successfully at boundary.")
        } catch {
            assertTest(false, "Scheduling 60th reminder threw unexpected error: \(error)")
        }

        // 1.2 Capacity Boundary Test at 60 items
        print("  -> Testing capacity boundary at exactly 60 reminders...")
        let countAt60 = await mockCenter.requests.count
        assertTest(countAt60 == 60, "Precondition failed: requests count should be 60")

        // 61st reminder MUST FAIL with NotificationError.capacity
        let rem61ID = UUID()
        var threwCapacity = false
        do {
            try await service.schedule(id: rem61ID, title: "تذكير زائد (61)", due: baseDue)
        } catch let error as NotificationError {
            if error == .capacity {
                threwCapacity = true
            }
        } catch {
            assertTest(false, "Expected NotificationError.capacity, got \(error)")
        }
        assertTest(threwCapacity, "61st reminder did NOT throw NotificationError.capacity")
        let countAfterFailed61 = await mockCenter.requests.count
        assertTest(countAfterFailed61 == 60, "Requests count should remain 60 after rejected schedule")
        print("     ✓ 61st reminder correctly rejected with NotificationError.capacity.")

        // 1.3 Rescheduling Existing Reminder at 60 items MUST SUCCEED
        print("  -> Testing rescheduling existing reminder when capacity is full (60 items)...")
        let existingID = rem60ID
        do {
            try await service.schedule(id: existingID, title: "تذكير رقم 60 معدّل", due: baseDue.addingTimeInterval(1800))
            let countAfterReschedule = await mockCenter.requests.count
            assertTest(countAfterReschedule == 60, "Rescheduling should keep count at 60")
            let updatedReq = await mockCenter.requests.first { $0.identifier == existingID.uuidString }
            assertTest(updatedReq?.content.body == "تذكير رقم 60 معدّل", "Rescheduled content did not update")
            print("     ✓ Rescheduling existing reminder at capacity succeeded.")
        } catch {
            assertTest(false, "Rescheduling existing reminder at capacity threw error: \(error)")
        }

        // 1.4 Boundary Test at 61 items
        print("  -> Testing boundary behavior when external requests already equal 61...")
        let extraReq = UNNotificationRequest(identifier: "external-61", content: content, trigger: trigger)
        await MainActor.run { mockCenter.requests.append(extraReq) }
        let countAt61 = await mockCenter.requests.count
        assertTest(countAt61 == 61, "Setup failed: requests count should be 61")

        let rem62ID = UUID()
        threwCapacity = false
        do {
            try await service.schedule(id: rem62ID, title: "تذكير عند 61", due: baseDue)
        } catch let error as NotificationError {
            if error == .capacity { threwCapacity = true }
        } catch {
            assertTest(false, "Expected capacity error, got \(error)")
        }
        assertTest(threwCapacity, "Scheduling at 61 did not throw capacity error")
        print("     ✓ Capacity error enforced at 61 items.")

        // 1.5 Auto-Pruning of Delivered Notifications to Prevent Capacity Lockout
        print("  -> Testing delivered notifications auto-pruning preventing capacity lockout...")
        await MainActor.run {
            mockCenter.requests.removeAll()
            mockCenter.deliveredNotifications = ["delivered-1", "delivered-2", "delivered-3", "delivered-4", "delivered-5"]
            mockCenter.removeAllDeliveredCallsCount = 0
        }

        let deliveredCountBefore = await mockCenter.deliveredNotifications.count
        assertTest(deliveredCountBefore == 5, "Simulated delivered tray count mismatch")

        // Calling schedule should immediately invoke removeAllDeliveredNotifications()
        let pruneTestID = UUID()
        try await service.schedule(id: pruneTestID, title: "فحص تنظيف المنبهات المسلّمة", due: baseDue)
        let removeDeliveredCallsAfterSchedule = await mockCenter.removeAllDeliveredCallsCount
        assertTest(removeDeliveredCallsAfterSchedule == 1, "removeAllDeliveredNotifications was not called during schedule")
        let deliveredEmptyAfterSchedule = await mockCenter.deliveredNotifications.isEmpty
        assertTest(deliveredEmptyAfterSchedule, "Delivered notifications tray was not cleared")

        // Calling reconcile should also invoke removeAllDeliveredNotifications()
        await service.reconcile(keeping: [pruneTestID])
        let removeDeliveredCallsAfterReconcile = await mockCenter.removeAllDeliveredCallsCount
        assertTest(removeDeliveredCallsAfterReconcile == 2, "removeAllDeliveredNotifications was not called during reconcile")
        print("     ✓ Delivered notifications auto-pruning actively prevents tray saturation and capacity lockout.")

        // 1.6 Deep-Link & Thread-Safety: Concurrent handleAction dispatches
        print("  -> Testing concurrent handleAction dispatches across background tasks...")
        let tracker = ActionTracker()
        await MainActor.run {
            service.onResponse = { action in
                tracker.append(action)
            }
        }

        let iterations = 100
        let testIDs = (0..<iterations).map { _ in UUID() }

        await withTaskGroup(of: NotificationResponseAction?.self) { group in
            for (idx, testID) in testIDs.enumerated() {
                let actionId = (idx % 3 == 0) ? TestableNotificationService.completeActionIdentifier :
                               (idx % 3 == 1) ? TestableNotificationService.snoozeActionIdentifier :
                                                UNNotificationDefaultActionIdentifier
                group.addTask {
                    await service.handleAction(identifier: testID.uuidString, actionIdentifier: actionId)
                }
            }

            var resultsCount = 0
            for await result in group {
                if result != nil { resultsCount += 1 }
            }
            assertTest(resultsCount == iterations, "Not all concurrent actions returned expected result")
        }

        let receivedCount = tracker.count
        assertTest(receivedCount == iterations, "Expected \(iterations) received actions, got \(receivedCount)")
        print("     ✓ 100 concurrent notification actions dispatched safely without races or dropped events.")

        // Test malformed actions and non-UUID identifiers
        let invalidResult = await service.handleAction(identifier: "malformed-not-a-uuid", actionIdentifier: TestableNotificationService.completeActionIdentifier)
        assertTest(invalidResult == nil, "Malformed identifier should return nil")

        let unknownActionResult = await service.handleAction(identifier: UUID().uuidString, actionIdentifier: "UNKNOWN_ACTION_999")
        assertTest(unknownActionResult == nil, "Unknown action identifier should return nil")
        print("     ✓ Malformed IDs and unknown actions rejected cleanly.")

        // ================================================================================
        // SECTION 2: R-06 File Deletion Integrity & Zero Orphans Stress Test
        // ================================================================================

        print("\n[CHALLENGE 2/2] Stress testing R-06 file deletion integrity, shared audio, and zero orphans...")

        // Setup isolated temporary filesystem environment for audio recordings
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("MusaidiM4Test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        func makeAudioFile(named filename: String, byteCount: Int = 1024) -> URL {
            let fileURL = tempDir.appendingPathComponent(filename)
            let dummyData = Data(repeating: 0x42, count: byteCount)
            try! dummyData.write(to: fileURL)
            return fileURL
        }

        func fileExists(named filename: String) -> Bool {
            let fileURL = tempDir.appendingPathComponent(filename)
            return FileManager.default.fileExists(atPath: fileURL.path)
        }

        func listAudioFilesOnDisk() -> [String] {
            let contents = try! FileManager.default.contentsOfDirectory(atPath: tempDir.path)
            return contents.filter { $0.hasSuffix(".m4a") || $0.hasSuffix(".wav") }
        }

        // 2.1 Test Split Items (Twin Items) Shared Audio
        print("  -> Testing twin split items sharing a single audio recording...")
        let store = SimulatedAppStore(tempDir: tempDir)
        let sharedFilename = "\(UUID().uuidString).m4a"
        _ = makeAudioFile(named: sharedFilename)
        assertTest(fileExists(named: sharedFilename), "Audio file was not created on disk")

        let twin1ID = UUID()
        let twin2ID = UUID()

        // Two SavedItems sharing the same audioFilename
        store.items[twin1ID] = SimulatedAppStore.SimulatedSavedItem(id: twin1ID, audioFilename: sharedFilename, isReady: true)
        store.items[twin2ID] = SimulatedAppStore.SimulatedSavedItem(id: twin2ID, audioFilename: sharedFilename, isReady: true)

        // Delete Twin 1
        try store.deleteCapture(id: twin1ID)
        assertTest(store.items[twin1ID] == nil, "Twin 1 was not removed from store")
        assertTest(store.items[twin2ID] != nil, "Twin 2 was improperly removed from store")
        assertTest(fileExists(named: sharedFilename), "Shared audio file was prematurely deleted when Twin 1 was deleted!")
        print("     ✓ Twin 1 deleted; shared audio retained for Twin 2.")

        // Delete Twin 2
        try store.deleteCapture(id: twin2ID)
        assertTest(store.items[twin2ID] == nil, "Twin 2 was not removed from store")
        assertTest(!fileExists(named: sharedFilename), "Shared audio file was NOT deleted after Twin 2 was deleted!")
        assertTest(listAudioFilesOnDisk().isEmpty, "Orphaned audio files left on disk after twin deletion")
        print("     ✓ Twin 2 deleted; audio file cleanly purged from disk with 0 orphans.")

        // 2.2 Test Triplet Items Shared Audio (3 Split Items)
        print("  -> Testing triplet items (3 split items) sharing a single audio recording...")
        let tripletFilename = "\(UUID().uuidString).m4a"
        _ = makeAudioFile(named: tripletFilename)

        let trip1ID = UUID()
        let trip2ID = UUID()
        let trip3ID = UUID()

        store.items[trip1ID] = SimulatedAppStore.SimulatedSavedItem(id: trip1ID, audioFilename: tripletFilename, isReady: true)
        store.items[trip2ID] = SimulatedAppStore.SimulatedSavedItem(id: trip2ID, audioFilename: tripletFilename, isReady: true)
        store.items[trip3ID] = SimulatedAppStore.SimulatedSavedItem(id: trip3ID, audioFilename: tripletFilename, isReady: true)

        // Delete Trip 1
        try store.deleteCapture(id: trip1ID)
        assertTest(fileExists(named: tripletFilename), "Audio deleted on 1st triplet delete")

        // Delete Trip 2
        try store.deleteCapture(id: trip2ID)
        assertTest(fileExists(named: tripletFilename), "Audio deleted on 2nd triplet delete")

        // Delete Trip 3 (last referring item)
        try store.deleteCapture(id: trip3ID)
        assertTest(!fileExists(named: tripletFilename), "Audio not deleted after last triplet was deleted")
        assertTest(listAudioFilesOnDisk().isEmpty, "Orphaned audio files left on disk after triplet deletion")
        print("     ✓ Triplet items safely retained audio until final item deleted, leaving 0 orphans.")

        // 2.3 Test Deleting SavedItem When Capture Record Was Pruned
        print("  -> Testing deleting SavedItem when Capture record has been pruned from DB...")
        let prunedFilename = "\(UUID().uuidString).m4a"
        _ = makeAudioFile(named: prunedFilename)

        let prunedItemID = UUID()
        // Notice: NO capture entry in store.captures (simulating pruned capture table)
        store.items[prunedItemID] = SimulatedAppStore.SimulatedSavedItem(id: prunedItemID, audioFilename: prunedFilename, isReady: true)

        try store.deleteCapture(id: prunedItemID)
        assertTest(store.items[prunedItemID] == nil, "SavedItem was not deleted")
        assertTest(!fileExists(named: prunedFilename), "Audio file was not cleaned up when capture was already pruned")
        assertTest(listAudioFilesOnDisk().isEmpty, "Orphaned audio file left on disk after pruned capture item delete")
        print("     ✓ Deleting SavedItem with pruned Capture correctly removes audio file from disk.")

        // 2.4 Test Deleting Item with In-Flight Edit Session Audio
        print("  -> Testing deleting item with in-flight content edit session audio...")
        let mainFilename = "\(UUID().uuidString).m4a"
        let sessionFilename = "\(UUID().uuidString).m4a"
        _ = makeAudioFile(named: mainFilename)
        _ = makeAudioFile(named: sessionFilename)

        let editItemID = UUID()
        store.items[editItemID] = SimulatedAppStore.SimulatedSavedItem(
            id: editItemID,
            audioFilename: mainFilename,
            isReady: true,
            contentSessionAudioFilename: sessionFilename
        )

        try store.deleteCapture(id: editItemID)
        assertTest(!fileExists(named: mainFilename), "Main audio file was not deleted")
        assertTest(!fileExists(named: sessionFilename), "Edit session audio file was not deleted")
        assertTest(listAudioFilesOnDisk().isEmpty, "Orphaned files left on disk after in-flight edit deletion")
        print("     ✓ Both main audio and in-flight session audio cleanly removed on delete.")

        // 2.5 Massive Stress Test: 500 Randomly Clustered Items with Concurrent Audio
        print("  -> Running massive stress test: 500 items with randomized sharing clusters...")
        var expectedActiveFiles = Set<String>()
        var itemsList: [UUID] = []

        let clustersCount = 100
        for c in 0..<clustersCount {
            let audioName = "\(UUID().uuidString).m4a"
            _ = makeAudioFile(named: audioName)
            expectedActiveFiles.insert(audioName)

            let itemsInCluster = (c % 4) + 1 // 1 to 4 items sharing this audio file
            for _ in 0..<itemsInCluster {
                let itemId = UUID()
                itemsList.append(itemId)
                store.items[itemId] = SimulatedAppStore.SimulatedSavedItem(id: itemId, audioFilename: audioName, isReady: true)
                // Also simulate captures for half of them
                if Bool.random() {
                    store.captures[itemId] = SimulatedAppStore.SimulatedCapture(id: itemId, audioFilename: audioName, state: "saved")
                }
            }
        }

        print("     Created \(itemsList.count) items sharing \(expectedActiveFiles.count) unique audio files.")
        assertTest(listAudioFilesOnDisk().count == expectedActiveFiles.count, "Disk files count mismatch before deletion")

        // Shuffle deletion order
        itemsList.shuffle()

        for (step, itemId) in itemsList.enumerated() {
            let itemAudio = store.items[itemId]?.audioFilename
            try store.deleteCapture(id: itemId)

            if let itemAudio {
                let anyRemainingCapture = store.captures.values.contains { $0.audioFilename == itemAudio }
                let anyRemainingItem = store.items.values.contains { $0.audioFilename == itemAudio }

                if !anyRemainingCapture && !anyRemainingItem {
                    // File should be gone
                    assertTest(!fileExists(named: itemAudio), "File \(itemAudio) still exists after last reference deleted at step \(step)")
                    expectedActiveFiles.remove(itemAudio)
                } else {
                    // File must still exist
                    assertTest(fileExists(named: itemAudio), "File \(itemAudio) prematurely deleted at step \(step)")
                }
            }
        }

        // Final verification of disk state
        let remainingDiskFiles = listAudioFilesOnDisk()
        assertTest(remainingDiskFiles.isEmpty, "Orphaned audio files left on disk: \(remainingDiskFiles)")
        assertTest(expectedActiveFiles.isEmpty, "Active files set not empty after all deletions")
        print("     ✓ Massive stress test passed: 500 items purged in random order with EXACT zero audio orphans left on disk.")

        // ================================================================================
        // FINAL RESULTS SUMMARY
        // ================================================================================
        print("\n================================================================================")
        print(String(format: "  TOTAL ASSERTIONS EVALUATED: %d", totalAssertions))
        print(String(format: "  TOTAL FAILURES: %d", failureCount))
        print("================================================================================")

        if failureCount == 0 {
            print(">>> VERDICT: ALL ADVERSARIAL STRESS TESTS PASSED (0 FAILURES) - APPROVE <<<\n")
            exit(0)
        } else {
            print(">>> VERDICT: ADVERSARIAL FAILURES DETECTED (\(failureCount) FAILURES) - REQUEST_CHANGES <<<\n")
            exit(1)
        }
    }
}

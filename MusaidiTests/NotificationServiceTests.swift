import Foundation
import Testing
import UserNotifications
import SwiftData
import MusaidiCore
@testable import Musaidi

@MainActor
final class MockNotificationCenter: NotificationCenterManaging {
    weak var delegate: (any UNUserNotificationCenterDelegate)?
    var status: UNAuthorizationStatus = .authorized
    var requestAuthResult: Bool = true
    var requests: [UNNotificationRequest] = []
    var registeredCategories: Set<UNNotificationCategory> = []
    var delivered = Set<String>()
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
        requests.removeAll { identifiers.contains($0.identifier) }
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        delivered.subtract(identifiers)
        removeDeliveredCallsCount += 1
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        registeredCategories = categories
    }
}

@Suite @MainActor struct NotificationServiceTests {
    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    @Test func categoryRegistrationAndActionDefinitions() {
        let mockCenter = MockNotificationCenter()
        let service = NotificationService(center: mockCenter)
        #expect(mockCenter.delegate === service)
        #expect(mockCenter.registeredCategories.count == 1)

        let category = try! #require(mockCenter.registeredCategories.first)
        #expect(category.identifier == NotificationService.reminderCategoryIdentifier)
        #expect(category.actions.count == 2)

        let completeAction = try! #require(category.actions.first(where: { $0.identifier == NotificationService.completeActionIdentifier }))
        #expect(completeAction.title == "إتمام")
        #expect(completeAction.options.isEmpty)

        let snoozeAction = try! #require(category.actions.first(where: { $0.identifier == NotificationService.snoozeActionIdentifier }))
        #expect(snoozeAction.title == "تأجيل ساعة")
        #expect(snoozeAction.options.isEmpty)
    }

    @Test func schedulingAndReconciliationKeepDeliveredReminders() async throws {
        let mockCenter = MockNotificationCenter()
        let service = NotificationService(center: mockCenter)
        let id = UUID()
        let due = Date().addingTimeInterval(3600)

        let previous = UUID()
        mockCenter.delivered = [previous.uuidString]
        try await service.schedule(id: id, title: "شراء قهوة", due: due)
        #expect(mockCenter.delivered == [previous.uuidString])
        #expect(mockCenter.addedRequests.count == 1)
        #expect(mockCenter.addedRequests.first?.content.categoryIdentifier == NotificationService.reminderCategoryIdentifier)

        await service.reconcile(keeping: [id])
        #expect(mockCenter.delivered == [previous.uuidString])
        mockCenter.delivered.insert(id.uuidString)
        service.cancel(id: previous)
        #expect(mockCenter.delivered == [id.uuidString])
    }

    @Test func capacityLimitEnforcedAt60() async throws {
        let mockCenter = MockNotificationCenter()
        let service = NotificationService(center: mockCenter)
        let due = Date().addingTimeInterval(3600)

        let content = UNMutableNotificationContent()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let trigger = UNCalendarNotificationTrigger(dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: due), repeats: false)

        for i in 0..<60 {
            let req = UNNotificationRequest(identifier: "existing-\(i)", content: content, trigger: trigger)
            mockCenter.requests.append(req)
        }

        // 61st unique reminder must throw capacity
        let newID = UUID()
        await #expect(throws: NotificationError.capacity) {
            try await service.schedule(id: newID, title: "تذكير زائد", due: due)
        }

        // Rescheduling an existing reminder within 60 items is permitted
        let existingUUID = UUID()
        let existingReq = UNNotificationRequest(identifier: existingUUID.uuidString, content: content, trigger: trigger)
        mockCenter.requests[0] = existingReq
        try await service.schedule(id: existingUUID, title: "تحديث التذكير", due: due)
    }

    @Test func authorizationDeniedThrowsDeniedError() async {
        let mockCenter = MockNotificationCenter()
        mockCenter.status = .denied
        let service = NotificationService(center: mockCenter)

        await #expect(throws: NotificationError.denied) {
            try await service.schedule(id: UUID(), title: "فحص الصلاحية", due: Date().addingTimeInterval(3600))
        }
    }

    @Test func authorizationNotDeterminedRequestsPermission() async throws {
        let mockCenter = MockNotificationCenter()
        mockCenter.status = .notDetermined
        mockCenter.requestAuthResult = true
        let service = NotificationService(center: mockCenter)

        try await service.schedule(id: UUID(), title: "طلب صلاحية", due: Date().addingTimeInterval(3600))
        #expect(mockCenter.status == .authorized)
        #expect(mockCenter.addedRequests.count == 1)
    }

    @Test func handleActionDispatchesCorrectEnumCases() async {
        let service = NotificationService(center: MockNotificationCenter())
        let testID = UUID()

        var handledActions: [NotificationResponseAction] = []
        service.onResponse = { action in
            handledActions.append(action)
        }

        let completeResult = await service.handleAction(identifier: testID.uuidString, actionIdentifier: NotificationService.completeActionIdentifier)
        #expect(completeResult == .complete(testID))

        let snoozeResult = await service.handleAction(identifier: testID.uuidString, actionIdentifier: NotificationService.snoozeActionIdentifier)
        #expect(snoozeResult == .snooze(testID))

        let openResult = await service.handleAction(identifier: testID.uuidString, actionIdentifier: UNNotificationDefaultActionIdentifier)
        #expect(openResult == .open(testID))

        let malformedResult = await service.handleAction(identifier: "invalid-uuid", actionIdentifier: NotificationService.completeActionIdentifier)
        #expect(malformedResult == nil)

        let unknownResult = await service.handleAction(identifier: testID.uuidString, actionIdentifier: "CUSTOM_UNKNOWN_ACTION")
        #expect(unknownResult == nil)

        #expect(handledActions == [.complete(testID), .snooze(testID), .open(testID)])
    }

    @Test func appStoreCoordinatesCompleteAndSnoozeActions() async throws {
        let container = try makeContainer()
        let mockCenter = MockNotificationCenter()
        let notificationService = NotificationService(center: mockCenter)
        let store = AppStore(container: container, notifications: notificationService)

        let itemID = UUID()
        let initialDue = Date().addingTimeInterval(3600)
        let draft = ItemDraft(transcript: "اتصال بالطبيب", kind: .reminder, title: "اتصال بالطبيب", project: nil, due: initialDue)
        let item = SavedItem(id: itemID, draft: draft); item.isReady = true
        store.context.insert(item); try store.context.save()

        // 1. Test Snooze via notification action
        let targetSnoozeDate = initialDue.addingTimeInterval(3600)
        let snoozeSuccess = await store.snooze(id: itemID, to: targetSnoozeDate)
        #expect(snoozeSuccess)
        let snoozedItem = try #require(try store.item(itemID))
        #expect(snoozedItem.due == targetSnoozeDate)
        #expect(snoozedItem.completedAt == nil)

        // 2. Test Complete via notification action
        store.complete(id: itemID)
        let completedItem = try #require(try store.item(itemID))
        #expect(completedItem.completedAt != nil)

        // 3. Test Deep-link Open action
        _ = await notificationService.handleAction(identifier: itemID.uuidString, actionIdentifier: UNNotificationDefaultActionIdentifier)
        #expect(store.selectedReminderID == itemID)
    }
}

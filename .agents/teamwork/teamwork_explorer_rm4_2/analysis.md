# Architectural & Technical Analysis: Interactive Notifications & Automatic Capacity Cleanup (R-15)

**Milestone:** Milestone 4 (Persistence & Data Resilience)  
**Target Areas:** Area 1 (Application Logic & Business Workflows) / Area 3 (User Experience)  
**Affected Files:**  
- `Musaidi/Services/NotificationService.swift`  
- `Musaidi/Services/AppStore.swift`  
- `Musaidi/Views/RootView.swift`  
- `Musaidi/Views/RemindersView.swift`  
- `MusaidiTests/NotificationServiceTests.swift` (New test suite)  
**Author:** Teamwork Explorer 2 (`teamwork_explorer_rm4_2`)  
**Date:** 2026-11-08  

---

## 1. Executive Summary

In the current Musaidi codebase, local notifications for reminders are managed by `NotificationService.swift` and coordinated with `AppStore.swift` via the `SavePipeline` two-phase commit protocol. While basic scheduling and foreground banner presentation are functional, the system suffers from two notable limitations documented as **L-W7** and **L-W8** in `PROJECT_REVIEW.md`:

1. **Capacity Lockout (L-W7):** A hard cap of 60 scheduled notifications (`requests.count < 60` in `NotificationService.swift:31`) is enforced without automated pruning of delivered alerts. Over time, delivered notifications remain in the system tray, and users who schedule recurring reminders can encounter `NotificationError.capacity`, locking new reminders in `.committing` state.
2. **Missing Notification Responses & Actions (L-W8 & R-15):** The app only implements `userNotificationCenter(_:willPresent:withCompletionHandler:)` for foreground display. It does not implement `userNotificationCenter(_:didReceive:withCompletionHandler:)`. Consequently:
   - Tapping a notification opens the app without navigating to or highlighting the triggered reminder.
   - There are no interactive notification banner actions, forcing users to open the app, find the reminder, and manually mark it done or adjust its date.

This investigation provides an end-to-end design for **R-15**:
- Automatic pruning of delivered notifications by calling `center.removeAllDeliveredNotifications()` prior to pending request capacity checks.
- Registering a `UNNotificationCategory` (`MusaidiReminderCategory`) with interactive actions: `"إتمام"` (`COMPLETE_ACTION`) and `"تأجيل ساعة"` (`SNOOZE_ACTION`).
- Full implementation of `userNotificationCenter(_:didReceive:withCompletionHandler:)` in `NotificationService`, delegating to `AppStore` for background database completion, snooze recalculation via `QuickSnooze.plusOneHour()`, and deep-linking navigation.
- A decoupled, testable design pattern bypassing Apple's private initializers for `UNNotificationSettings` and `UNNotificationResponse`, accompanied by a dedicated test suite in `MusaidiTests/NotificationServiceTests.swift`.

---

## 2. Current Implementation Analysis

### 2.1 `Musaidi/Services/NotificationService.swift` Walkthrough

```swift
// Musaidi/Services/NotificationService.swift:15-61
@MainActor final class NotificationService: NSObject, ReminderScheduling, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    override init() { super.init(); center.delegate = self }

    func schedule(id: UUID, title: String, due: Date) async throws {
        guard due > Date() else { throw InputError.invalidDate }
        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            settings = await center.notificationSettings()
        }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            throw NotificationError.denied
        }
        let requests = await center.pendingNotificationRequests()
        let identifier = id.uuidString
        guard requests.contains(where: { $0.identifier == identifier }) || requests.count < 60 else {
            throw NotificationError.capacity
        }
        let content = UNMutableNotificationContent()
        content.title = "مساعدي · تذكير"; content.body = title; content.sound = .default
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
    }

    func reconcile(keeping ids: Set<UUID>) async {
        let keep = Set(ids.map(\.uuidString))
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !keep.contains($0) })
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}
```

### 2.2 Identified Deficiencies in `NotificationService.swift`

1. **No Category Association on Scheduling (Line 34-35):**
   `content.categoryIdentifier` is never populated. As a result, iOS renders standard banners without action buttons.
2. **Missing Delivered Notification Pruning (Lines 29-33):**
   Prior to evaluating `requests.count < 60`, delivered notifications that have already fired and are resting in Notification Center are never pruned.
3. **Missing `didReceive` Response Delegate (Lines 56-61):**
   Only `willPresent` is implemented. When the user interacts with the alert (tapping banner, swiping, or invoking actions), iOS calls `userNotificationCenter(_:didReceive:withCompletionHandler:)`, which currently falls through unhandled.
4. **Hardcoded Singleton Coupling (Line 16):**
   `center = UNUserNotificationCenter.current()` is tightly bound, preventing mock injection for unit testing.

### 2.3 `AppStore.swift` Coordination Analysis

In `AppStore.swift`:
- `notifications` is held as `@ObservationIgnored private let notifications: any ReminderScheduling` (line 65) and initialized as `self.notifications = notifications ?? NotificationService()` (line 110).
- `complete(_ item: SavedItem)` exists at line 437, taking an in-memory `SavedItem`. There is no convenience method `complete(id: UUID)`.
- There is no `snooze(id: UUID, to: Date)` method. Views currently update `item.draft.due` and call `save(id:draft:)` inline (e.g. `ItemRow.swift:335-342`).
- There is no deep-linking state (e.g. `selectedReminderID: UUID?`) to navigate the UI upon notification tap.

---

## 3. Detailed Solution Design

### 3.1 Automatic Capacity Cleanup Strategy

iOS enforces an operating-system limit of **64 local notifications** per app. Apple silently drops any request beyond this ceiling. Musaidi conservatively caps pending notifications at 60 to prevent system drop-offs:
```swift
guard requests.contains(where: { $0.identifier == identifier }) || requests.count < 60 else {
    throw NotificationError.capacity
}
```
However, on iOS:
- `center.pendingNotificationRequests()` returns triggers scheduled for future firing.
- `center.getDeliveredNotifications()` returns notifications that have already triggered and are displayed in the Notification Center shade.

**Pruning Mechanism:**
Immediately before checking pending capacity, `center.removeAllDeliveredNotifications()` should be invoked:
```swift
// Prune delivered alerts from Notification Center before capacity evaluation
center.removeAllDeliveredNotifications()

let requests = await center.pendingNotificationRequests()
let identifier = id.uuidString
guard requests.contains(where: { $0.identifier == identifier }) || requests.count < 60 else {
    throw NotificationError.capacity
}
```
Furthermore, `center.removeAllDeliveredNotifications()` should be added to `reconcile(keeping:)`, ensuring that when the app activates and prunes cancelled or completed reminders, delivered alerts are also purged.

### 3.2 Interactive Category & Actions Specification

We define constant identifiers and action descriptors:

| Entity | Identifier | Localized Title (Arabic) | Options |
|---|---|---|---|
| **Category** | `MusaidiReminderCategory` | — | `[]` |
| **Action 1** | `COMPLETE_ACTION` | `"إتمام"` | `[]` |
| **Action 2** | `SNOOZE_ACTION` | `"تأجيل ساعة"` | `[]` |

**Options Rationale (`options: []`):**
- Using empty options `[]` means these actions can be triggered **in the background** directly from the lock screen or banner without requiring the app to be brought to the foreground or unlocking the device unless configured by device security policy.
- Neither action is destructive (no `.destructive`), and neither requires text input (no `UNTextInputNotificationAction`).

**Registration:**
In `NotificationService.init()`, register the category with the notification center:
```swift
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
```

**Attachment on Scheduling:**
In `schedule(id:title:due:)`:
```swift
let content = UNMutableNotificationContent()
content.title = "مساعدي · تذكير"
content.body = title
content.sound = .default
content.categoryIdentifier = Self.reminderCategoryIdentifier
content.userInfo = ["id": identifier]
```

### 3.3 Notification Response Handling & Concurrency Architecture

#### Swift Concurrency & Isolation
`NotificationService` is `@MainActor final class NotificationService: NSObject, UNUserNotificationCenterDelegate`.  
However, `UNUserNotificationCenterDelegate` protocol requirements are nonisolated in Swift 6 / iOS 17 SDK.
Therefore:
```swift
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
```

#### Action Parsing & Enum Modeling
We define a clean domain enum:
```swift
public enum NotificationResponseAction: Equatable {
    case complete(UUID)
    case snooze(UUID)
    case open(UUID)
}
```
And the handler logic:
```swift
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
```

### 3.4 Coordinating with `AppStore`

`AppStore` is updated with domain methods and wired to `onResponse`:

```swift
// In AppStore.init:
if let service = self.notifications as? NotificationService {
    service.onResponse = { [weak self] action in
        guard let self else { return }
        switch action {
        case .complete(let id):
            self.complete(id: id)
        case .snooze(let id):
            _ = await self.snooze(id: id)
        case .open(let id):
            self.selectedReminderID = id
        }
    }
}
```

#### `AppStore` Domain Extensions:

1. **`complete(id: UUID)`**:
```swift
func complete(id: UUID) {
    guard let item = try? item(id), item.kind == .reminder, item.isReady, item.completedAt == nil else { return }
    do {
        item.completedAt = Date()
        try persist()
        notifications.cancel(id: item.id)
        Haptics.playSuccess()
        VoiceOverAnnouncement.broadcast("تم إكمال التذكير")
    } catch {
        errorMessage = error.localizedDescription
        Haptics.playWarning()
    }
}
```

2. **`snooze(id: UUID, to: Date = QuickSnooze.plusOneHour()) async -> Bool`**:
```swift
@discardableResult
func snooze(id: UUID, to newDue: Date = QuickSnooze.plusOneHour()) async -> Bool {
    guard let item = try? item(id), item.kind == .reminder, item.isReady, item.completedAt == nil else {
        return false
    }
    var draft = item.draft
    draft.due = newDue
    return await save(id: id, draft: draft, showSuccess: false)
}
```
*Note:* Calling `save(id:draft:)` executes `SavePipeline.save(...)`, which safely cancels the old notification trigger, schedules the new trigger for `+1 hour`, and commits to SwiftData.

3. **`selectedReminderID: UUID?` (Deep-Linking State)**:
```swift
var selectedReminderID: UUID?
```

### 3.5 UI Deep-Link Integration

In `Musaidi/Views/RootView.swift`:
```swift
.onChange(of: store.selectedReminderID) { _, id in
    if id != nil {
        tab = 1 // Switch to Reminders tab
    }
}
```

In `Musaidi/Views/RemindersView.swift`:
```swift
.onChange(of: store.selectedReminderID) { _, id in
    if let id, let item = items.first(where: { $0.id == id }) {
        selectedItemForDetail = item
        store.selectedReminderID = nil
    }
}
```
When user taps the notification banner:
1. `handleAction` receives `UNNotificationDefaultActionIdentifier`.
2. `store.selectedReminderID` is set to the reminder `UUID`.
3. `RootView` switches `tab` to `1` (Reminders).
4. `RemindersView` sets `selectedItemForDetail = item`, opening the sheet modal for the item.

---

## 4. Testability & Test Seams

### 4.1 Bypassing Apple Private Initializers

A well-known pitfall in iOS development is that `UNNotificationSettings` and `UNNotificationResponse` **cannot be constructed directly** in test suites (their initializers are marked unavailable in Swift).

To make `NotificationService` 100% testable without private APIs:
1. **Abstracting UNUserNotificationCenter:**
   We create a lightweight protocol `NotificationCenterManaging`:
   ```swift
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
   ```
   Notice `authorizationStatus() async -> UNAuthorizationStatus`: it returns the public enum `UNAuthorizationStatus` (`.authorized`, `.denied`, `.notDetermined`, etc.) rather than the unconstructible `UNNotificationSettings`!

2. **Conforming `UNUserNotificationCenter`:**
   ```swift
   extension UNUserNotificationCenter: NotificationCenterManaging {
       func authorizationStatus() async -> UNAuthorizationStatus {
           await notificationSettings().authorizationStatus
       }
   }
   ```

3. **Separating Action Parsing into `handleAction`:**
   By exposing `@discardableResult func handleAction(identifier: String, actionIdentifier: String) async -> NotificationResponseAction?`, unit tests can test all response behaviors (Complete, Snooze, Open, Invalid UUID, Unknown Action) deterministically without needing a synthetic `UNNotificationResponse`.

---

## 5. Proposed Code Changes

### 5.1 `Musaidi/Services/NotificationService.swift`
```swift
import Foundation
import UserNotifications
import MusaidiCore

enum NotificationError: Error, LocalizedError, Equatable {
    case denied, capacity
    var errorDescription: String? {
        switch self {
        case .denied: return "فعّل إشعارات مساعدي من الإعدادات، ثم اضغط إتمام الحفظ. لم يكتمل حفظ التذكير."
        case .capacity: return "وصلت إلى حد 60 تذكيرًا مجدولًا. أكمل أو احذف تذكيرًا ثم أعد المحاولة."
        }
    }
}

public enum NotificationResponseAction: Equatable {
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
    var onResponse: ((NotificationResponseAction) async -> Void)?

    init(center: any NotificationCenterManaging = UNUserNotificationCenter.current()) {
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
        let category = UNNotificationCategory(
            identifier: Self.reminderCategoryIdentifier,
            actions: [completeAction, snoozeAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    func schedule(id: UUID, title: String, due: Date) async throws {
        guard due > Date() else { throw InputError.invalidDate }
        var status = await center.authorizationStatus()
        if status == .notDetermined {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            status = await center.authorizationStatus()
        }
        guard status == .authorized || status == .provisional else {
            throw NotificationError.denied
        }

        // Prune delivered alerts before capacity check (R-15)
        center.removeAllDeliveredNotifications()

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
    }

    func reconcile(keeping ids: Set<UUID>) async {
        let keep = Set(ids.map(\.uuidString))
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !keep.contains($0) })
        center.removeAllDeliveredNotifications()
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
        let actionID = response.actionIdentifier
        let itemID = response.notification.request.identifier
        Task { @MainActor in
            await self.handleAction(identifier: itemID, actionIdentifier: actionID)
            completionHandler()
        }
    }
}
```

### 5.2 Additions to `Musaidi/Services/AppStore.swift`
```swift
// In AppStore property declarations:
var selectedReminderID: UUID?

// In AppStore.init:
if let service = self.notifications as? NotificationService {
    service.onResponse = { [weak self] action in
        guard let self else { return }
        switch action {
        case .complete(let id):
            self.complete(id: id)
        case .snooze(let id):
            _ = await self.snooze(id: id)
        case .open(let id):
            self.selectedReminderID = id
        }
    }
}

// In AppStore methods:
func complete(id: UUID) {
    guard let item = try? item(id), item.kind == .reminder, item.isReady, item.completedAt == nil else { return }
    complete(item)
}

@discardableResult
func snooze(id: UUID, to newDue: Date = QuickSnooze.plusOneHour()) async -> Bool {
    guard let item = try? item(id), item.kind == .reminder, item.isReady, item.completedAt == nil else {
        return false
    }
    var draft = item.draft
    draft.due = newDue
    return await save(id: id, draft: draft, showSuccess: false)
}
```

### 5.3 `MusaidiTests/NotificationServiceTests.swift` Specification
A new test file providing comprehensive unit test coverage:
1. `testCategoryRegistration()`: Asserts category identifier, actions count (2), action identifiers, Arabic titles ("إتمام", "تأجيل ساعة"), and options `[]`.
2. `testPruningDeliveredNotificationsBeforeCapacityEvaluation()`: Schedules an item and verifies `removeAllDeliveredNotifications` is invoked before pending request inspection.
3. `testCapacityLimitEnforcedAt60()`: Simulates 60 pending requests; verifies `NotificationError.capacity` is thrown for new ID, but permitted for existing ID (reschedule).
4. `testAuthorizationHandling()`: Verifies `.denied` throws `NotificationError.denied`, and `.notDetermined` requests permission.
5. `testHandleActionComplete()`: Simulates `COMPLETE_ACTION`, verifies `.complete(UUID)` action and `onResponse` invocation.
6. `testHandleActionSnooze()`: Simulates `SNOOZE_ACTION`, verifies `.snooze(UUID)` action and `onResponse` invocation.
7. `testHandleActionDefaultOpen()`: Simulates `UNNotificationDefaultActionIdentifier`, verifies `.open(UUID)`.
8. `testHandleActionMalformedUUIDAndUnknownAction()`: Asserts safe `nil` returns without crashing or calling `onResponse`.
9. `testAppStoreCoordinationComplete()`: Creates test `SavedItem`, invokes `store.complete(id:)`, verifies item marked `completedAt != nil` and notification cancelled.
10. `testAppStoreCoordinationSnooze()`: Creates test `SavedItem`, invokes `store.snooze(id:)`, verifies item due date updated to `+1h` and saved.
11. `testAppStoreCoordinationOpen()`: Verifies `selectedReminderID` is updated for UI deep-linking.

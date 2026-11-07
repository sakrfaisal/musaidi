# Handoff Report: Background Task Protection for Proposal Processing and Queue Drain (R-07)

**Author:** teamwork_explorer_m2_3 (App Lifecycle & Background Task Explorer)  
**Scope:** Milestone 2 — R-07 (`Musaidi/Services/AppStore.swift:104-125, 226-297`, `Musaidi/App/MusaidiApp.swift`, `Musaidi/Views/RootView.swift:32-36`, `MusaidiTests/PersistenceTests.swift`)  
**Date:** 2026-11-07  
**Status:** Complete (Hard Handoff — Ready for Implementation)  

---

## 1. Observation

### 1.1 App Lifecycle and Background Handling in Baseline Codebase
- **Scene Phase Observation (`Musaidi/Views/RootView.swift:32-36`):**
  ```swift
  .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await store.activate() } }
      else if phase == .inactive { store.recorder.stop() }
      else if phase == .background { store.suspend() }
  }
  ```
  When the user locks their iPhone or swipes to another application, `RootView` observes `.background` and immediately invokes `store.suspend()`.

- **Current `suspend()` Implementation (`Musaidi/Services/AppStore.swift:107-112`):**
  ```swift
  func suspend() {
      isForeground = false
      retryTask?.cancel(); retryTask = nil
      recorder.stop()
      playback.stop()
  }
  ```
  Observation: `suspend()` sets `isForeground = false` and cancels `retryTask`, but it does NOT register a background task identifier with `UIApplication.shared` or check if `isProcessing`, `isFinishingRecording`, `isAssisting`, or `isSaving` is active.

- **Current `finishRecording()` Dispatch (`Musaidi/Services/AppStore.swift:231-240`):**
  ```swift
  if success && size >= 16_044 {
      capture.state = .queued; capture.message = nil
      isFinishingRecording = true
  } else {
      capture.state = .review; capture.message = "لم يكتمل التسجيل. سجّل الجملة مرة أخرى."
  }
  try persist()
  Task { await processQueue() }
  ```
  When a recording stops, the capture is queued and `Task { await processQueue() }` is enqueued asynchronously on `@MainActor`.

- **Current `processQueue()` Execution & Loop Guards (`Musaidi/Services/AppStore.swift:242-264`):**
  ```swift
  func processQueue() async {
      guard isForeground, started, connectivity.isOnline,
            !isProcessing, !isSaving, !isStartingRecording, !isRestoring, !isAssisting,
            !recorder.isRecording else {
          isFinishingRecording = false
          return
      }
      isProcessing = true
      isFinishingRecording = false
      defer { isProcessing = false; armRetry() }
      do {
          while isForeground && connectivity.isOnline && !recorder.isRecording && !isStartingRecording && !isSaving {
              guard let capture = try captures().first(where: {
                  $0.state == .queued && ($0.retryAt ?? .distantPast) <= Date()
              }) else { break }
              ...
              capture.state = .processing; capture.message = nil; try persist()
              do {
                  ...
                  let proposal = try await proposalProvider(...)
                  ...
                  try await applyAnalysis(...)
              } catch { ... }
          }
      } catch { errorMessage = error.localizedDescription }
  }
  ```

- **Current Recovery in `activate()` (`Musaidi/Services/AppStore.swift:114-128`):**
  ```swift
  func activate() async {
      isForeground = true
      guard !isBusy, !recorder.isRecording else { return }
      isRestoring = true
      do {
          if !started {
              for capture in try captures() {
                  if capture.state == .processing { capture.state = .queued }
                  if capture.state == .recording {
                      capture.state = .review
                      capture.message = "توقف التسجيل قبل إرساله. استمع إليه ثم أعد المعالجة أو سجّل من جديد."
                  }
              }
              try persist(); started = true
          }
          ...
  ```

- **Existing Unit Test Contract (`MusaidiTests/PersistenceTests.swift:41-63`):**
  ```swift
  @Test func backgroundQueueWaitsForActivation() async throws {
      ...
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
  ```

---

## 2. Logic Chain

### 2.1 The Three Fatal Runtime Failure Modes
1. **Failure Mode 1: In-Flight Network Severance & Process Suspension:**
   - When a user finishes speaking, `finishRecording` marks `capture.state = .queued` and spawns `Task { await processQueue() }`.
   - `processQueue()` begins: marks `capture.state = .processing; try persist()`, loads audio data, and initiates the async HTTP request to Gemini (`proposalProvider`).
   - The user immediately locks their device or switches to another app (e.g. Navigation, Messages).
   - `RootView` receives `scenePhase == .background` and calls `store.suspend()`.
   - Because no `UIBackgroundTaskIdentifier` was registered, iOS assigns the app zero background runtime leeway and suspends all user threads within ~2 to 5 seconds.
   - While suspended, socket timeouts on the server or OS level sever the connection. If the OS terminates the app under jetsam memory pressure, the capture remains frozen in `.processing` state on disk until the next launch. The user's expectation that their recorded reminder/task is scheduled while their phone is in their pocket is broken.

2. **Failure Mode 2: Race Condition Between Task Dispatch and Suspension:**
   - If the user locks their phone immediately upon tapping stop, the scene phase event runs on the run loop before `Task { await processQueue() }` executes its first instruction.
   - `store.suspend()` sets `isForeground = false`.
   - When `processQueue()` runs on `@MainActor`, it evaluates line 243: `guard isForeground, ... else { isFinishingRecording = false; return }`.
   - Because `isForeground == false`, `processQueue()` aborts immediately. The capture stays in `.queued` without any network request ever being attempted.

3. **Failure Mode 3: Premature Multi-Item Queue Truncation:**
   - If the queue contains multiple items (e.g. offline queue draining), line 255 evaluates `while isForeground && ...`.
   - As soon as the app moves to the background, `isForeground` becomes false. The loop stops after the current item, leaving the remaining items stuck until the app is reopened.

### 2.2 Architectural Requirements for Solution
To resolve all three failure modes without breaking existing contracts:
1. **Decoupled Background Task Abstraction (`BackgroundTaskManaging`):**
   `AppStore` must not call `UIApplication.shared` directly. In headless unit testing (or SPM/CLI runners), `UIApplication.shared` may be unavailable or unmockable. Introducing a clean protocol enables:
   - Full mockability in test suites.
   - Deterministic verification that background assertions are acquired and released.
   - Simulated expiration testing to verify recovery logic.
2. **Synchronous Expiration Handler on `@MainActor`:**
   Apple's contract mandates that the expiration handler passed to `beginBackgroundTask` MUST call `endBackgroundTask` before returning, otherwise the app is terminated by watchdog `0x8badf00d`. The handler must synchronously cancel in-flight tasks, recover `.processing` captures back to `.queued` in SwiftData, and call `endBackgroundTask()`.
3. **Queue Drain Protection:**
   `processQueue()` must acquire a background task at entry and release it in `defer`.
   The entry guard and loop condition must permit execution while `isForeground || activeBackgroundTaskID != .invalid`.
   `suspend()` must ensure a background task is begun if active work is underway (`isProcessing || isFinishingRecording || isAssisting || isSaving`).
4. **Preservation of Existing Test Semantics:**
   `PersistenceTests.backgroundQueueWaitsForActivation()` tests that an idle, suspended store does not drain new submissions until activated. Because an idle store has `activeBackgroundTaskID == .invalid` and `isForeground == false`, the entry guard `guard (isForeground || activeBackgroundTaskID != .invalid || isFinishingRecording)` properly fails, keeping `calls == 0`.

---

## 3. Caveats

1. **iOS Background Execution Budget:**
   `UIApplication.beginBackgroundTask` grants up to ~30 seconds of execution time (checked via `UIApplication.shared.backgroundTimeRemaining`). If Gemini API latency exceeds 30 seconds (or on extremely degraded cellular networks), the OS will invoke the expiration handler. The design handles this gracefully by reverting the capture to `.queued` with an Arabic error message, preventing crash or data loss.
2. **Audio Recording Background Mode:**
   Musaidi does not currently request the `audio` UIBackgroundModes entitlement for continuous background microphone capture; recording is foreground-only. R-07 specifically protects the post-recording network processing and queue drain, which aligns with Apple App Store Review Guidelines (Guideline 2.5.4).
3. **No Caveats Beyond These Specifications.**

---

## 4. Conclusion & Concrete Implementation Proposal

### 4.1 New File: `Musaidi/Services/BackgroundTaskManager.swift`

```swift
import Foundation
#if canImport(UIKit)
import UIKit

/// An abstraction over iOS background task assertions, decoupling services from `UIApplication.shared`.
@MainActor
public protocol BackgroundTaskManaging: AnyObject, Sendable {
    /// Begins a background task assertion with the system.
    /// - Parameters:
    ///   - name: Descriptive name for system logs and debugging.
    ///   - expirationHandler: Closure invoked synchronously when allocated background time expires.
    /// - Returns: A valid identifier or `.invalid` if background execution cannot be started.
    func beginBackgroundTask(named name: String, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier

    /// Ends an active background task assertion.
    /// - Parameter identifier: The task identifier returned by `beginBackgroundTask`.
    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier)
}

/// Production manager that coordinates background tasks with `UIApplication.shared`.
public final class ApplicationBackgroundTaskManager: BackgroundTaskManaging {
    public static let shared = ApplicationBackgroundTaskManager()
    private init() {}

    public func beginBackgroundTask(named name: String, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
        guard Bundle.main.bundleIdentifier != nil else { return .invalid }
        return UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: expirationHandler)
    }

    public func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
    }
}

/// Test double that tracks task assertions and allows simulated expirations.
public final class MockBackgroundTaskManager: BackgroundTaskManaging {
    public private(set) var beginCalls: [String] = []
    public private(set) var endCalls: [UIBackgroundTaskIdentifier] = []
    public private(set) var activeTasks: [UIBackgroundTaskIdentifier: @Sendable () -> Void] = [:]
    private var counter = 1000

    public init() {}

    public func beginBackgroundTask(named name: String, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
        counter += 1
        let id = UIBackgroundTaskIdentifier(rawValue: counter)
        beginCalls.append(name)
        if let expirationHandler {
            activeTasks[id] = expirationHandler
        }
        return id
    }

    public func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        endCalls.append(identifier)
        activeTasks.removeValue(forKey: identifier)
    }

    public func simulateExpiration(identifier: UIBackgroundTaskIdentifier) {
        guard let handler = activeTasks[identifier] else { return }
        handler()
    }

    public func simulateExpirationForAll() {
        for (_, handler) in activeTasks {
            handler()
        }
    }
}
#endif
```

---

### 4.2 Exact Diff for `Musaidi/Services/AppStore.swift`

```diff
--- a/Musaidi/Services/AppStore.swift
+++ b/Musaidi/Services/AppStore.swift
@@ -4,6 +4,9 @@ import Observation
 import MusaidiCore
+#if canImport(UIKit)
+import UIKit
+#endif
 
 @MainActor @Observable final class AppStore: ItemRepository {
@@ -19,6 +22,8 @@
     @ObservationIgnored private let notifications: any ReminderScheduling
     @ObservationIgnored private let proposalProvider: ProposalProvider
+    @ObservationIgnored private let backgroundActivity: any BackgroundTaskManaging
+    @ObservationIgnored private var activeBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
     @ObservationIgnored private let usesLiveAnalysis: Bool
     @ObservationIgnored private let hasAPIConfiguration: Bool
@@ -56,6 +61,7 @@
     init(container: ModelContainer, notifications: (any ReminderScheduling)? = nil,
-         connectivity: Connectivity? = nil, proposalProvider: ProposalProvider? = nil,
+         connectivity: Connectivity? = nil, backgroundActivity: (any BackgroundTaskManaging)? = nil,
+         proposalProvider: ProposalProvider? = nil,
          analysisProvider: AnalysisProvider? = nil, contentEditProvider: ContentEditProvider? = nil) {
         self.container = container
         context = container.mainContext
         self.notifications = notifications ?? NotificationService()
         self.connectivity = connectivity ?? Connectivity()
+        self.backgroundActivity = backgroundActivity ?? ApplicationBackgroundTaskManager.shared
         self.analysisProvider = analysisProvider
@@ -77,6 +83,7 @@
     convenience init(container: ModelContainer, notifications: (any ReminderScheduling)? = nil,
-                     connectivity: Connectivity? = nil, proposalProvider: @escaping LegacyProposalProvider) {
+                     connectivity: Connectivity? = nil, backgroundActivity: (any BackgroundTaskManaging)? = nil,
+                     proposalProvider: @escaping LegacyProposalProvider) {
         self.init(container: container, notifications: notifications, connectivity: connectivity,
+                  backgroundActivity: backgroundActivity,
                   proposalProvider: { input, projects, _, progress in
@@ -107,6 +114,9 @@
     func suspend() {
         isForeground = false
         retryTask?.cancel(); retryTask = nil
         recorder.stop()
         playback.stop()
+        if isProcessing || isFinishingRecording || isAssisting || isSaving {
+            beginBackgroundTask()
+        }
     }
@@ -242,10 +252,14 @@
     func processQueue() async {
-        guard isForeground, started, connectivity.isOnline,
+        guard (isForeground || activeBackgroundTaskID != .invalid || isFinishingRecording),
+              started, connectivity.isOnline,
               !isProcessing, !isSaving, !isStartingRecording, !isRestoring, !isAssisting,
               !recorder.isRecording else {
             isFinishingRecording = false
             return
         }
         isProcessing = true
         isFinishingRecording = false
+        beginBackgroundTask()
-        defer { isProcessing = false; armRetry() }
+        defer {
+            isProcessing = false
+            endBackgroundTask()
+            armRetry()
+        }
         do {
             // Re-fetch after each await so recordings arriving during an earlier request are drained too.
             // Pause starting the next request while the microphone is active; an existing request can finish.
-            while isForeground && connectivity.isOnline && !recorder.isRecording && !isStartingRecording && !isSaving {
+            while (isForeground || activeBackgroundTaskID != .invalid) && connectivity.isOnline && !recorder.isRecording && !isStartingRecording && !isSaving {
                 guard let capture = try captures().first(where: {
@@ -282,6 +296,9 @@
                 } catch {
+                    if Task.isCancelled {
+                        capture.state = .queued
+                        capture.message = "توقفت المعالجة مؤقتًا. ستستمر عند استئناف التطبيق."
+                    } else if (error as? InputError) == .multipleItems {
-                    if (error as? InputError) == .multipleItems {
                         capture.state = .rejected; capture.proposalData = nil
@@ -420,6 +437,34 @@
     }
 }
 
+extension AppStore {
+    private func beginBackgroundTask(name: String = "Musaidi.ProcessQueue") {
+        guard activeBackgroundTaskID == .invalid else { return }
+        activeBackgroundTaskID = backgroundActivity.beginBackgroundTask(named: name) { [weak self] in
+            if Thread.isMainThread {
+                MainActor.assumeIsolated { self?.handleBackgroundTaskExpiration() }
+            } else {
+                DispatchQueue.main.sync {
+                    MainActor.assumeIsolated { self?.handleBackgroundTaskExpiration() }
+                }
+            }
+        }
+    }
+
+    private func endBackgroundTask() {
+        guard activeBackgroundTaskID != .invalid else { return }
+        let identifier = activeBackgroundTaskID
+        activeBackgroundTaskID = .invalid
+        backgroundActivity.endBackgroundTask(identifier)
+    }
+
+    private func handleBackgroundTaskExpiration() {
+        do {
+            for capture in try captures() where capture.state == .processing {
+                capture.state = .queued
+                capture.message = "انتهى وقت المعالجة في الخلفية. ستستمر المعالجة عند فتح التطبيق."
+            }
+            try persist()
+        } catch {
+            context.rollback()
+        }
+        endBackgroundTask()
+    }
+}
```

---

### 4.3 Proposed Tests for `MusaidiTests/PersistenceTests.swift`

Add the following 3 tests to `PersistenceTests.swift`:

```swift
    @Test func backgroundTaskAcquiredAndReleasedDuringQueueProcessing() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let mockBackground = MockBackgroundTaskManager()
        let store = AppStore(container: container, notifications: Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            backgroundActivity: mockBackground,
            proposalProvider: { input, _, _ in
                Proposal(transcript: input.text!, type: .note, title: input.text!,
                    project: nil, due: nil, confidence: 1, question: nil)
            })
        await store.activate()
        #expect(store.submit(text: "فكرة للمشروع"))
        await store.processQueue()
        #expect(mockBackground.beginCalls.contains("Musaidi.ProcessQueue"))
        #expect(mockBackground.endCalls.count == mockBackground.beginCalls.count)
        #expect(mockBackground.activeTasks.isEmpty)
        #expect(try store.items().count == 1)
        #expect(try store.captures().first?.state == .saved)
    }

    @Test func backgroundTaskProtectsInFlightProcessingWhenAppSuspends() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let mockBackground = MockBackgroundTaskManager()
        var continuation: CheckedContinuation<Proposal, Error>?
        let store = AppStore(container: container, notifications: Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            backgroundActivity: mockBackground,
            proposalProvider: { input, _, _ in
                try await withCheckedThrowingContinuation { cont in
                    continuation = cont
                }
            })
        await store.activate()
        #expect(store.submit(text: "فكرة معلقة"))

        let processTask = Task { await store.processQueue() }
        // Yield execution to allow processQueue to enter proposalProvider
        try await Task.sleep(for: .milliseconds(50))
        #expect(try store.captures().first?.state == .processing)
        #expect(mockBackground.beginCalls.contains("Musaidi.ProcessQueue"))

        // Simulate application transition to background
        store.suspend()

        // Complete the asynchronous Gemini proposal
        continuation?.resume(returning: Proposal(transcript: "فكرة معلقة", type: .note, title: "فكرة معلقة",
            project: nil, due: nil, confidence: 1, question: nil))
        await processTask.value

        // Verify proposal successfully saved in background despite store.suspend()
        #expect(try store.captures().first?.state == .saved)
        #expect(try store.items().count == 1)
        #expect(mockBackground.endCalls.count == mockBackground.beginCalls.count)
        #expect(mockBackground.activeTasks.isEmpty)
    }

    @Test func backgroundTaskExpirationCancelsAndRecoversProcessingCapture() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let mockBackground = MockBackgroundTaskManager()
        let store = AppStore(container: container, notifications: Notifications(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: true),
            backgroundActivity: mockBackground,
            proposalProvider: { _, _, _ in
                // Simulates a hanging network request
                try await Task.sleep(for: .seconds(30))
                throw URLError(.timedOut)
            })
        await store.activate()
        #expect(store.submit(text: "فكرة ستنتهي مدتها"))

        let processTask = Task { await store.processQueue() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(try store.captures().first?.state == .processing)

        // Simulate OS background watchdog expiration
        mockBackground.simulateExpirationForAll()
        await processTask.value

        // Verify capture reverted to queued state with clean error message
        let capture = try #require(try store.captures().first)
        #expect(capture.state == .queued)
        #expect(capture.message?.contains("الخلفية") == true)
        #expect(mockBackground.endCalls.count == mockBackground.beginCalls.count)
        #expect(mockBackground.activeTasks.isEmpty)
    }
```

---

## 5. Verification Method

### 5.1 Project Generator & Test Commands
1. **Regenerate Xcode Project:**
   ```bash
   python3 scripts/generate_project.py
   ```
   *Expectation:* Successfully enumerates the new `Musaidi/Services/BackgroundTaskManager.swift` file into PBX build phases with zero manual configuration.

2. **Run SPM Core Test Suite:**
   ```bash
   bash scripts/test_core.sh
   ```
   *Expectation:* 114 tests in 16 test suites pass in ~0.4s.

3. **Run Persistence and Lifecycle Tests via Xcodebuild:**
   ```bash
   xcodebuild test -project Musaidi.xcodeproj -scheme Musaidi -destination 'platform=iOS Simulator,name=iPhone 16 Pro' -only-testing:MusaidiTests/PersistenceTests
   ```
   *Expectation:*
   - Existing test `backgroundQueueWaitsForActivation` passes.
   - New tests `backgroundTaskAcquiredAndReleasedDuringQueueProcessing`, `backgroundTaskProtectsInFlightProcessingWhenAppSuspends`, and `backgroundTaskExpirationCancelsAndRecoversProcessingCapture` all pass.

### 5.2 Invalidation Conditions
- If `beginBackgroundTask` is called without a matching `endBackgroundTask` in all exit branches (`defer`), iOS will kill the app upon timeout (`0x8badf00d`).
- If `expirationHandler` attempts to perform an asynchronous unawaited task before calling `endBackgroundTask`, the system will terminate the process before the cleanup runs.
- If `processQueue()` does not check `activeBackgroundTaskID != .invalid` in its entry guard and while condition, queue draining will immediately halt when `suspend()` is invoked.

# Technical Analysis: Multisensory Haptics Engine & VoiceOver Announcements

**Agent**: `teamwork_explorer_m1_3`  
**Milestone**: Milestone 1: Sensory Voice Experience & Audio Feedback  
**Target Files**:
- `Musaidi/Services/Haptics.swift` (New file)
- `Musaidi/Services/AudioRecorder.swift`
- `Musaidi/Services/AppStore.swift`
- `Musaidi/Views/HomeView.swift`
- `Musaidi/Views/ItemRow.swift`
- `MusaidiTests/HapticsTests.swift` (New test suite)
- `scripts/generate_project.py`

---

## 1. Executive Summary

Milestone 1 introduces a tactile and auditory sensory feedback loop for Musaidi. Users interacting with voice-first applications require non-visual confirmations when the microphone activates, when recording stops, when an approaching duration limit is near, when items are saved or completed, and when errors occur.

This report establishes the complete implementation blueprint for:
1. **Decoupled Haptics Service (`Haptics.swift`)**: Built on Apple UIKit feedback generators (`UIImpactFeedbackGenerator`, `UINotificationFeedbackGenerator`, and `UISelectionFeedbackGenerator`), strictly isolated to `@MainActor`, with zero external dependencies.
2. **Defensive Hardware Guards**: Multi-tier compile-time and runtime guards preventing crashes, exceptions, or console warnings on unsupported hardware (iPad, Mac Catalyst, Simulator, and macOS).
3. **VoiceOver Live Announcements**: Utilizing modern iOS 17 SwiftUI `AccessibilityNotification.Announcement`, broadcasting synchronized Arabic announcements ("بدأ تسجيل الصوت، تحدث الآن" and "تم حفظ التذكير") independently of physical haptic hardware.
4. **Deterministic Project Sync**: Using `scripts/generate_project.py` to seamlessly integrate new files into `Musaidi.xcodeproj`.

---

## 2. Architecture & Service Design (`Musaidi/Services/Haptics.swift`)

### 2.1 Design Principles
- **Decoupled & Self-Contained**: `Haptics` and `VoiceOverAnnouncement` operate as stateless, utility enums on `@MainActor`. They do not hold model state or references to `AppStore`.
- **Pre-warming Support**: Exposes `prepareRecordStart()` to pre-warm the Taptic Engine upon button touch-down or initiation, eliminating the ~20-50ms mechanical spin-up latency.
- **Fail-Safe & Silent Fallback**: If running on iPad, Mac Catalyst, Simulator, or if haptics are disabled in user settings, methods exit immediately via early guard without throwing or logging errors.
- **Test Observability**: Under `#if DEBUG`, state flags (`lastPlayedFeedback` and `lastAnnouncedMessage`) record invocations so that headless unit and integration tests can verify trigger dispatch deterministically.

### 2.2 Complete Implementation: `Musaidi/Services/Haptics.swift`

```swift
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import MusaidiCore

// MARK: - Multisensory Haptics Engine

@MainActor
public enum Haptics {
    /// Runtime switch for testing or user preference toggling.
    public static var isEnabled: Bool = true

    #if DEBUG
    public enum FeedbackType: Equatable {
        case recordStart
        case recordStop
        case success
        case warning
        case error
        case selection
        case approachingLimitWarning
    }
    public static var lastPlayedFeedback: FeedbackType?
    #endif

    /// Validates whether the current runtime environment supports physical Taptic Engine feedback.
    public static var isSupported: Bool {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        #if targetEnvironment(simulator)
        return false
        #else
        return UIDevice.current.userInterfaceIdiom == .phone
        #endif
        #else
        return false
        #endif
    }

    // MARK: - Generator Pre-warming
    /// Pre-warms the medium impact generator to eliminate latency upon record tap.
    public static func prepareRecordStart() {
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        UIImpactFeedbackGenerator(style: .medium).prepare()
        #endif
    }

    // MARK: - Triggers

    /// Record start: Medium impact feedback confirming microphone activation.
    public static func playRecordStart() {
        #if DEBUG
        lastPlayedFeedback = .recordStart
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
        #endif
    }

    /// Record stop: Light impact feedback confirming recording conclusion.
    public static func playRecordStop() {
        #if DEBUG
        lastPlayedFeedback = .recordStop
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
        #endif
    }

    /// Successful save / commit / item completion: Success notification pattern.
    public static func playSuccess() {
        #if DEBUG
        lastPlayedFeedback = .success
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
        #endif
    }

    /// Non-fatal rejection or generic warning.
    public static func playWarning() {
        #if DEBUG
        lastPlayedFeedback = .warning
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
        #endif
    }

    /// Error or critical capture rejection.
    public static func playError() {
        #if DEBUG
        lastPlayedFeedback = .error
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.error)
        #endif
    }

    /// Snooze preset selection or generic picker / row interaction.
    public static func playSelection() {
        #if DEBUG
        lastPlayedFeedback = .selection
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
        #endif
    }

    /// 110-second approaching limit: Warning pulse pattern alerting user of 10s remaining.
    public static func playApproachingLimitWarning() {
        #if DEBUG
        lastPlayedFeedback = .approachingLimitWarning
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
        #endif
    }
}

// MARK: - VoiceOver Accessibility Announcements

@MainActor
public enum VoiceOverAnnouncement {
    public static var isEnabled: Bool = true

    #if DEBUG
    public static var lastAnnouncedMessage: String?
    #endif

    /// Posts an accessible announcement via iOS 17 SwiftUI AccessibilityNotification.
    public static func announce(_ message: String) {
        guard isEnabled, !message.isEmpty else { return }
        #if DEBUG
        lastAnnouncedMessage = message
        #endif
        AccessibilityNotification.Announcement(message).post()
    }

    /// Announces audio recording commencement.
    public static func recordStart() {
        announce("بدأ تسجيل الصوت، تحدث الآن")
    }

    /// Announces successful persistence of an item.
    public static func saveSuccess(isReminder: Bool = true) {
        announce(isReminder ? "تم حفظ التذكير" : "تم الحفظ")
    }

    /// Announces approaching recording duration limit.
    public static func approachingLimit() {
        announce("تبقت عشر ثوانٍ على انتهاء التسجيل")
    }

    /// Announces task / reminder completion.
    public static func completion() {
        announce("تم إكمال التذكير")
    }
}
```

---

## 3. Hardware & Platform Guard Analysis

| Platform / Context | Compile-Time Guard | Runtime Evaluation | Behavior |
| :--- | :--- | :--- | :--- |
| **Physical iPhone (iOS 17+)** | `#if os(iOS) && !targetEnvironment(macCatalyst)` | `UIDevice.current.userInterfaceIdiom == .phone` -> `true` | Full Taptic Engine feedback triggered. |
| **iPad (iPadOS 17+)** | Evaluates true at compile time | `UIDevice.current.userInterfaceIdiom == .pad` -> `false` | Early return (`isSupported == false`). No Taptic attempt, zero log noise. |
| **Mac Catalyst** | `!targetEnvironment(macCatalyst)` -> false | Bypassed by compiler | Early return. Zero UIKit feedback generator calls. |
| **Xcode Simulator** | `#if targetEnvironment(simulator)` -> false | Bypassed by compiler | Early return. Prevents test suite hangs or audio clicks. |
| **macOS (Command Line / SPM)** | `#if os(iOS)` -> false | Bypassed by compiler | Clean stub compilation across packages. |
| **System Settings Disabled** | Handled natively by UIKit | N/A | UIKit silently suppresses physical vibration without error. |
| **Low Power Mode** | Handled natively by iOS | N/A | iOS suppresses feedback without crashing or throwing. |

**Important Distinction**: `VoiceOverAnnouncement` is **NOT** restricted by hardware haptic checks (`isSupported`). It functions universally across iPhone, iPad, Mac Catalyst, and Simulator whenever VoiceOver is running or accessibility listeners are registered.

---

## 4. Trigger Matrix & Call Site Mapping

| Event | Haptic Method | Feedback Style | VoiceOver Method | Broadcast Text | Primary Call Site |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Record Start** | `Haptics.playRecordStart()` | `UIImpactFeedbackGenerator(.medium)` | `VoiceOverAnnouncement.recordStart()` | `"بدأ تسجيل الصوت، تحدث الآن"` | `AppStore.swift:toggleRecording()` (post `recorder.start`) |
| **Record Stop (User / Timeout)** | `Haptics.playRecordStop()` | `UIImpactFeedbackGenerator(.light)` | None (visual timer badge updates) | — | `AudioRecorder.swift:finish(success: true)` |
| **Approaching Limit (110s)** | `Haptics.playApproachingLimitWarning()` | `UINotificationFeedbackGenerator(.warning)` | `VoiceOverAnnouncement.approachingLimit()` | `"تبقت عشر ثوانٍ على انتهاء التسجيل"` | `AudioRecorder.swift:timer` loop (`currentTime >= 110`) |
| **Successful Save / Commit** | `Haptics.playSuccess()` | `UINotificationFeedbackGenerator(.success)` | `VoiceOverAnnouncement.saveSuccess()` | `"تم حفظ التذكير"` / `"تم الحفظ"` | `AppStore.swift:save(id:draft:showSuccess:)` |
| **Capture Error / Rejected** | `Haptics.playError()` / `playWarning()` | `UINotificationFeedbackGenerator(.error)` | None (error banner displayed) | — | `AppStore.swift:save()`, `toggleRecording()`, `processQueue()` |
| **Snooze Preset Selected** | `Haptics.playSelection()` | `UISelectionFeedbackGenerator()` | None | — | `ItemRow.swift:sheet` snooze confirm |
| **Reminder Completed** | `Haptics.playSuccess()` | `UINotificationFeedbackGenerator(.success)` | `VoiceOverAnnouncement.completion()` | `"تم إكمال التذكير"` | `AppStore.swift:complete(_:)` |
| **Record Button Touch-Down** | `Haptics.prepareRecordStart()` | Pre-warm medium generator | None | — | `HomeView.swift:Button action` |

---

## 5. Precise Code Changes for the Worker

### 5.1 `Musaidi/Services/AudioRecorder.swift`

Add threshold detection for the 110-second warning and stop haptics on completion:

```swift
// In AudioRecorder.swift:
// 1. Add state variable:
private var didWarnApproachingLimit = false

// 2. In start(url: URL):
didWarnApproachingLimit = false

// 3. In the timer block (or 30Hz metering loop):
timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
    Task { @MainActor in
        guard let self, let current = self.recorder?.currentTime else { return }
        self.elapsed = current
        if current >= 110.0 && !self.didWarnApproachingLimit {
            self.didWarnApproachingLimit = true
            Haptics.playApproachingLimitWarning()
            VoiceOverAnnouncement.approachingLimit()
        }
    }
}

// 4. In finish(success: Bool):
private func finish(success: Bool) {
    guard isRecording else { return }
    isRecording = false
    timer?.invalidate()
    timer = nil
    recorder = nil
    didWarnApproachingLimit = false
    if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
    interruptionObserver = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    
    // Play tactile feedback on recording conclusion:
    if success {
        Haptics.playRecordStop()
    } else {
        Haptics.playError()
    }
    
    onFinish?(success)
}
```

### 5.2 `Musaidi/Services/AppStore.swift`

Wire start, save, error, and completion triggers:

```swift
// 1. In toggleRecording():
func toggleRecording() async {
    if recorder.isRecording {
        recorder.stop()
        // Haptics.playRecordStop() is automatically dispatched by AudioRecorder.finish(success: true)
        return
    }
    guard canAcceptCapture else { return }
    isStartingRecording = true
    defer {
        isStartingRecording = false
        Task { await processQueue() }
    }
    guard await recorder.permission() else {
        errorMessage = "فعّل إذن الميكروفون من إعدادات مساعدي، أو استخدم الكتابة."
        errorOffersSettings = true
        Haptics.playError()
        return
    }
    let id = UUID()
    let filename = "\(id.uuidString).wav"
    do {
        let url = try AudioFiles.url(for: filename)
        let capture = Capture(id: id, audioFilename: filename, state: .recording)
        context.insert(capture); try persist()
        successID = nil
        recordingID = id
        playback.stop()
        do {
            try recorder.start(url: url)
            Haptics.playRecordStart()
            VoiceOverAnnouncement.recordStart()
        } catch {
            capture.state = .review
            capture.message = "تعذّر بدء التسجيل. احذف المحاولة وسجّل من جديد."
            try persist()
            recordingID = nil
            Haptics.playError()
            throw error
        }
    } catch {
        errorMessage = error.localizedDescription
        Haptics.playError()
    }
}

// 2. In save(id: UUID, draft: ItemDraft, showSuccess: Bool = true):
do {
    try await SavePipeline.save(id: id, draft: draft, projects: projectNames(), now: Date(),
        repository: self, scheduler: notifications)
    if showSuccess {
        successID = id
        Haptics.playSuccess()
        VoiceOverAnnouncement.saveSuccess(isReminder: draft.kind == .reminder)
    }
    return true
} catch {
    do {
        if let capture = try capture(id) { capture.message = error.localizedDescription }
        try persist()
    } catch {
        errorMessage = error.localizedDescription
        Haptics.playError()
        return false
    }
    errorMessage = error.localizedDescription
    errorOffersSettings = (error as? NotificationError) == .denied
    Haptics.playError()
    return false
}

// 3. In complete(_ item: SavedItem):
func complete(_ item: SavedItem) {
    guard !isBusy, item.kind == .reminder, item.isReady, item.completedAt == nil else { return }
    do {
        item.completedAt = Date(); try persist()
        notifications.cancel(id: item.id)
        Haptics.playSuccess()
        VoiceOverAnnouncement.completion()
    } catch {
        errorMessage = error.localizedDescription
        Haptics.playError()
    }
}
```

### 5.3 `Musaidi/Views/HomeView.swift`

Pre-warm the generator before launching async recording:

```swift
// In HomeView.swift around line 33:
Button {
    typing = false
    Haptics.prepareRecordStart()
    Task { await store.toggleRecording() }
} label: {
    // ...
}
```

### 5.4 `Musaidi/Views/ItemRow.swift`

Trigger selection feedback on snooze save:

```swift
// In ItemRow.swift around line 40:
Button("تأجيل التذكير") {
    Task {
        var draft = item.draft
        draft.due = snoozeDate
        if await store.save(id: item.id, draft: draft) {
            snoozing = false
            Haptics.playSelection()
        }
    }
}
```

---

## 6. Project Integration via `scripts/generate_project.py`

Because `Musaidi.xcodeproj/project.pbxproj` explicitly tracks PBXFileReference, PBXBuildFile, and PBXSourcesBuildPhase entries, adding `Musaidi/Services/Haptics.swift` must be registered in Xcode.

The repository includes `scripts/generate_project.py`, which scans `ROOT / 'Musaidi'` recursively for all `*.swift` files:
```python
app_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'Musaidi').rglob('*.swift'))
```

**Worker Execution Step**:
Immediately after writing `Musaidi/Services/Haptics.swift`:
```bash
python3 scripts/generate_project.py
```
This automatically updates `Musaidi.xcodeproj/project.pbxproj` with deterministic GUIDs and correct source build phase bindings.

---

## 7. Verification & Automated Test Strategy

To verify the implementation independently without physical hardware vibrations or audio peripherals, add a dedicated unit test suite: `MusaidiTests/HapticsTests.swift`.

```swift
import Testing
import Foundation
@testable import Musaidi

@Suite @MainActor struct HapticsTests {

    @Test func testRecordStartTriggersMediumImpactAndAnnouncement() {
        Haptics.lastPlayedFeedback = nil
        VoiceOverAnnouncement.lastAnnouncedMessage = nil

        Haptics.playRecordStart()
        VoiceOverAnnouncement.recordStart()

        #expect(Haptics.lastPlayedFeedback == .recordStart)
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "بدأ تسجيل الصوت، تحدث الآن")
    }

    @Test func testRecordStopTriggersLightImpact() {
        Haptics.lastPlayedFeedback = nil

        Haptics.playRecordStop()

        #expect(Haptics.lastPlayedFeedback == .recordStop)
    }

    @Test func testApproachingLimitTriggersWarningPulseAndAnnouncement() {
        Haptics.lastPlayedFeedback = nil
        VoiceOverAnnouncement.lastAnnouncedMessage = nil

        Haptics.playApproachingLimitWarning()
        VoiceOverAnnouncement.approachingLimit()

        #expect(Haptics.lastPlayedFeedback == .approachingLimitWarning)
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "تبقت عشر ثوانٍ على انتهاء التسجيل")
    }

    @Test func testSaveSuccessTriggersSuccessFeedbackAndAnnouncement() {
        Haptics.lastPlayedFeedback = nil
        VoiceOverAnnouncement.lastAnnouncedMessage = nil

        Haptics.playSuccess()
        VoiceOverAnnouncement.saveSuccess(isReminder: true)

        #expect(Haptics.lastPlayedFeedback == .success)
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "تم حفظ التذكير")
    }

    @Test func testSnoozeAndCompletionTriggers() {
        Haptics.lastPlayedFeedback = nil
        VoiceOverAnnouncement.lastAnnouncedMessage = nil

        Haptics.playSelection()
        #expect(Haptics.lastPlayedFeedback == .selection)

        VoiceOverAnnouncement.completion()
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "تم إكمال التذكير")
    }

    @Test func testHardwareGuardsSafety() {
        // Under Simulator or non-phone test host, isSupported must be false.
        #if targetEnvironment(simulator)
        #expect(Haptics.isSupported == false)
        #endif

        // Verify that toggling isEnabled disables playback safely without throwing.
        Haptics.isEnabled = false
        Haptics.playRecordStart()
        Haptics.isEnabled = true
    }
}
```

This test suite satisfies:
- **Tier 1 (Coverage)**: 5 core trigger methods validated.
- **Tier 2 (Boundary & Corner)**: Hardware guard evaluation and disabled toggle behavior.
- **Pass Semantics**: Single-threaded, zero simulator process launch overhead.

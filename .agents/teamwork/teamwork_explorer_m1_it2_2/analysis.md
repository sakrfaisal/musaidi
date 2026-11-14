# Technical Analysis: Remediation Item 2 — Haptics Persistence & Earcons Cleanup

**Author:** `teamwork_explorer_m1_it2_2`  
**Date:** 2026-11-07  
**Scope:** `Musaidi/Services/Haptics.swift`, `Musaidi/Views/SettingsView.swift`, `MusaidiTests/HapticsTests.swift`  
**Target Issue:** Reviewer Findings [Major] Haptic Feedback Setting Not Initialized on Cold Launch, [Minor] Unused `Earcons.playRecordCancel()`, and [Minor] `Earcons.play()` Spy Variable Assignment Sequence.

---

## 1. Executive Summary & Root Cause Analysis

### 1.1 Root Cause of Cold-Launch Persistence Defect
In `Musaidi/Services/Haptics.swift:14`, the multisensory haptics switch was declared as:
```swift
public static var isEnabled: Bool = true
```
This is a purely in-memory static variable with zero backing from persistent storage (`UserDefaults.standard`).

Meanwhile, in `Musaidi/Views/SettingsView.swift:9, 120-127`:
- A SwiftUI toggle binds to `@AppStorage("hapticFeedbackEnabled") private var hapticsEnabled = true`.
- Toggling the switch updates `UserDefaults.standard` under the raw key `"hapticFeedbackEnabled"` and triggers a `.onChange(of: hapticsEnabled)` closure that assigns `Haptics.isEnabled = newValue`.

**The Failure Mode:**
1. When a user disables "الاهتزازات التفاعلية" in Settings, `@AppStorage` writes `false` to `UserDefaults`, and `.onChange` sets `Haptics.isEnabled = false` in memory.
2. The user terminates the application (cold exit).
3. Upon subsequent app launch, iOS initializes Musaidi into `HomeView`. `SettingsView` is **never instantiated**.
4. Even if `SettingsView` were loaded, SwiftUI's `.onChange(of:)` modifier without `initial: true` does not fire on initial view rendering.
5. In memory, `Haptics.isEnabled` initializes to its default `true`.
6. When the user taps the microphone to record on `HomeView`, `Haptics.playRecordStart()` executes physical Taptic Engine impacts despite the user's explicit saved preference in `UserDefaults`.

### 1.2 Contrast with `Earcons.isEnabled`
`Earcons.isEnabled` (`Haptics.swift:154-168`) defined:
```swift
public static let defaultsKey = "acousticEarconsEnabled"
public static var isEnabled: Bool {
    get {
        if let override = _overrideEnabled { return override }
        let defaults = UserDefaults.standard
        if defaults.object(forKey: defaultsKey) == nil { return true }
        return defaults.bool(forKey: defaultsKey)
    }
    set { _overrideEnabled = newValue }
}
private static var _overrideEnabled: Bool?
```
While `Earcons` had persistent read backing via `defaultsKey`, it suffered from two secondary issues:
1. **Asymmetric Setter:** Setting `Earcons.isEnabled = false` only set `_overrideEnabled` without updating `UserDefaults.standard`, leaving programmatic toggling out of sync with persistence.
2. **Spy Assignment Sequence:** In `Earcons.play(_:type:)`, `lastPlayedSound = type` was assigned before `guard isEnabled else { return }`, recording a false spy invocation even when earcons were disabled.

### 1.3 `Earcons.playRecordCancel()` Architectural Assessment
In `Haptics.swift:185, 197-199`, `Earcons.playRecordCancel()` was defined with SystemSoundID 1115 (`jbl_cancel.caf`).
- Inspection across all 58 source files confirms: **zero callers in production code**.
- The app's recording flow is binary: tap to start, tap to stop & send. There is no swipe-to-cancel gesture or cancel button during recording in `HomeView`.
- In `PROJECT_REVIEW.md:420-423`, requirement **R-21** specifies only:
  > "Add system sound playback (`AudioServicesPlaySystemSound(1113)` on start, `1114` on stop) to complement haptics for hands-free and mounted phone usage, with a user toggle in `SettingsView`."
- Cancellation sound 1115 is unreferenced dead code that adds maintenance surface.

---

## 2. Architecture & Data Flow Design

### 2.1 State Synchronization Lifecycle

```
                    ┌──────────────────────────────────────────────┐
                    │               SettingsView                   │
                    │ @AppStorage(Haptics.defaultsKey) haptics     │
                    │ @AppStorage(Earcons.defaultsKey) earcons     │
                    └──────────────┬───────────────────────────────┘
                                   │
                    UI Toggle User Interaction
                                   │
               ┌───────────────────┴────────────────────┐
               ▼                                        ▼
    Writes to UserDefaults                 Triggers .onChange(of:)
 UserDefaults.standard["haptic..."]       Haptics.isEnabled = newValue
               │                                        │
               │                                        ▼
               │                           In-Memory Override Updated
               │                           _overrideEnabled = newValue
               │                                        │
               └───────────────────┬────────────────────┘
                                   │
                       Cold Launch Boundary
                     (App Terminated & Relaunched)
                                   │
                                   ▼
                       _overrideEnabled == nil
                                   │
                                   ▼
               ┌────────────────────────────────────────┐
               │    Haptics.isEnabled Computed Getter   │
               │  UserDefaults.standard.object(...)     │
               │         as? Bool ?? true               │
               └───────────────────┬────────────────────┘
                                   │
                 Evaluates to Saved User Preference (false)
                                   │
                                   ▼
                       Microphone Tap in HomeView
                       Haptics.playRecordStart()
                     guard isSupported, isEnabled
                                   │
                            [GUARD FAILS]
                                   │
                                   ▼
                    No Taptic Impact Played (CORRECT)
```

---

## 3. Detailed Proposed Code Changes

### 3.1 `Musaidi/Services/Haptics.swift`

#### Change 1: Back `Haptics.isEnabled` by `UserDefaults`
```swift
// MARK: - Multisensory Haptics Engine

@MainActor
public enum Haptics {
    public static let defaultsKey = "hapticFeedbackEnabled"

    /// Runtime switch backed by UserDefaults, with in-memory override support for testing.
    public static var isEnabled: Bool {
        get {
            if let override = _overrideEnabled { return override }
            return UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true
        }
        set {
            _overrideEnabled = newValue
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
        }
    }
    private static var _overrideEnabled: Bool?

    #if DEBUG
    public static func resetOverride() {
        _overrideEnabled = nil
    }
    #endif
```

#### Change 2: Clean `Earcons` Engine & Align Setter Parity
- Make `Earcons.isEnabled` setter update `UserDefaults.standard`.
- Add `resetOverride()` under `#if DEBUG`.
- Remove dead `recordCancelSoundID: SystemSoundID = 1115`, `case recordCancel`, and `playRecordCancel()`.
- Move `#if DEBUG lastPlayedSound = type #endif` inside `guard isEnabled else { return }`.

```swift
// MARK: - Acoustic Earcons Engine (R-21)

@MainActor
public enum Earcons {
    public static let defaultsKey = "acousticEarconsEnabled"

    /// Runtime switch backed by UserDefaults, with in-memory override support for testing.
    public static var isEnabled: Bool {
        get {
            if let override = _overrideEnabled { return override }
            return UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true
        }
        set {
            _overrideEnabled = newValue
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
        }
    }
    private static var _overrideEnabled: Bool?

    #if DEBUG
    public static func resetOverride() {
        _overrideEnabled = nil
    }
    #endif

    public enum SoundType: Equatable, Sendable {
        case recordStart
        case recordStop
        case success
        case warning
    }

    #if DEBUG
    public static var lastPlayedSound: SoundType?
    #endif

    public static let recordStartSoundID: SystemSoundID = 1113 // begin_record.caf
    public static let recordStopSoundID: SystemSoundID = 1114  // end_record.caf
    public static let successSoundID: SystemSoundID = 1025     // payment_success.caf
    public static let warningSoundID: SystemSoundID = 1053     // buzz.caf

    public static func playRecordStart() {
        play(recordStartSoundID, type: .recordStart)
    }

    public static func playRecordStop() {
        play(recordStopSoundID, type: .recordStop)
    }

    public static func playSuccess() {
        play(successSoundID, type: .success)
    }

    public static func playWarning() {
        play(warningSoundID, type: .warning)
    }

    private static func play(_ soundID: SystemSoundID, type: SoundType) {
        guard isEnabled else { return }
        #if DEBUG
        lastPlayedSound = type
        #endif
        #if os(iOS) && !targetEnvironment(macCatalyst)
        AudioServicesPlaySystemSound(soundID)
        #endif
    }
}
```

### 3.2 `Musaidi/Views/SettingsView.swift`

- Replace hardcoded string `"hapticFeedbackEnabled"` with `Haptics.defaultsKey`.
- Add bidirectional synchronization for both toggles via `.onChange`:

```swift
    @AppStorage(Earcons.defaultsKey) private var earconsEnabled = true
    @AppStorage(Haptics.defaultsKey) private var hapticsEnabled = true
...
            // MARK: - Sensory & Feedback Section (R-21)
            Section {
                Toggle(isOn: $earconsEnabled) {
                    Label("أصوات التأكيد", systemImage: "speaker.wave.2")
                        .foregroundStyle(Theme.ink)
                }
                .tint(Theme.action)
                .onChange(of: earconsEnabled) { _, newValue in
                    Earcons.isEnabled = newValue
                }

                Toggle(isOn: $hapticsEnabled) {
                    Label("الاهتزازات التفاعلية", systemImage: "iphone.radiowaves.left.and.right")
                        .foregroundStyle(Theme.ink)
                }
                .tint(Theme.action)
                .onChange(of: hapticsEnabled) { _, newValue in
                    Haptics.isEnabled = newValue
                }
            } header: {
                Text("التنبيهات الحسية والصوتية")
            } footer: {
                Text("تساعد أصوات التأكيد على معرفة بدء التسجيل وإنهائه عند تثبيت الجهاز في السيارة أو استخدام الحامل المكتبي.")
            }.listRowBackground(Theme.surface)
```

### 3.3 `MusaidiTests/HapticsTests.swift`

1. **Add `testHapticsDefaultsAndPersistence`:**
   - Tests default value `true` when key is missing from `UserDefaults`.
   - Tests that setting `Haptics.isEnabled = false` updates both in-memory override and `UserDefaults`.
   - Simulates cold launch via `Haptics.resetOverride()` to verify that `Haptics.isEnabled` continues to return `false`.
   - Tests re-enabling back to `true`.
   - Cleans up `UserDefaults`.

2. **Update `testEarconsDefaultsAndPersistence`:**
   - Replaces `testEarconsDefaultsAndToggle`.
   - Tests default value `true`.
   - Tests `UserDefaults` persistence.
   - Tests spy variable guard: when `Earcons.isEnabled = false`, `Earcons.lastPlayedSound` remains `nil`.
   - Simulates cold launch via `Earcons.resetOverride()`.
   - Tests re-enabling and confirms sound is recorded.

3. **Update `testEarconsTriggersAndSoundIDs`:**
   - Removes `playRecordCancel()` and `recordCancelSoundID == 1115`.

---

## 4. Alternative Consideration: Hooking `Earcons.playRecordCancel()`
If the team chooses to retain `playRecordCancel()` instead of removing it, here is the exact integration architecture required:
1. In `AudioRecorder.swift`:
   ```swift
   func cancel() {
       guard isRecording else { return }
       recorder?.stop()
       finish(success: false, cancelled: true)
   }
   ```
2. In `AudioRecorder.finish`:
   ```swift
   if cancelled {
       Earcons.playRecordCancel()
       Haptics.playWarning()
   } else if success {
       Haptics.playRecordStop()
   } else {
       Haptics.playWarning()
   }
   ```
3. In `HomeView.swift`:
   Introduce a drag/swipe gesture on `HeroRecordButtonContent` that calls `store.cancelRecording()`, purging the temporary `.wav` file.

**Recommendation:** Proceed with **Removal**. Musaidi's single-button tap-to-start / tap-to-stop model has no cancellation UI in Milestone 1. Keeping dead code is an anti-pattern. If swipe-to-cancel is designed during Milestone 5 (presentation modularity), the method and sound ID can be added alongside the UI interaction.

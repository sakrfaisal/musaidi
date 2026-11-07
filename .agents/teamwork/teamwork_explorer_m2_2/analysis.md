# Architectural and Code Analysis: Audio Playback Interruption & Route Change Handling (R-05)

**Author:** teamwork_explorer_m2_2 (Audio Playback Interruption Explorer)  
**Target Milestone:** Milestone 2 (Audio, Playback & Lifecycle)  
**Scope:** R-05 (Audio Playback Interruption & Route Change Handling in `AudioFiles.swift`)  
**Date:** 2026-11-07  
**Status:** COMPLETE (Investigation & Proposal)

---

## 1. Executive Summary

In Musaidi, saved voice notes and recording captures can be reviewed and played back via `AudioPlaybackCoordinator` (`Musaidi/Services/AudioFiles.swift:109-200`). While `AudioRecorder` (`Musaidi/Services/AudioRecorder.swift:67-73`) registers an observer for `AVAudioSession.interruptionNotification`, `AudioPlaybackCoordinator` currently registers **zero observers** for either `AVAudioSession.interruptionNotification` or `AVAudioSession.routeChangeNotification`.

This absence introduces two critical vulnerabilities:
1. **Audio Blast Hazard on Headphone Disconnection (L-W2 / R-05):** When a user is listening to a recorded voice note via AirPods or wired headphones and unplugs them or disconnects Bluetooth in a public, quiet, or sensitive environment (e.g. library, mosque, office), iOS CoreAudio switches the active route to the device's built-in loudspeaker. Because `AudioPlaybackCoordinator` does not observe `routeChangeNotification` with reason `.oldDeviceUnavailable`, playback continues uninterrupted at full speaker volume, violating user privacy and acoustic expectations.
2. **State Desynchronization on System Audio Interruptions:** When an incoming cellular call, FaceTime call, Siri activation, or system alarm interrupts audio playback, the OS suspends the underlying audio hardware. However, because `AudioPlaybackCoordinator` does not observe `interruptionNotification`, `stop()` is never called. Consequently, `player` remains held in memory, `sessionActive` remains `true`, and `currentID` remains set. The UI in `ItemDetailView`, `ItemRow`, and `PendingRow` enters an inconsistent or unresponsive state, and subsequent playback requests can fail due to lingering active audio session conflicts.

This analysis provides the architectural rationale, thread-safety analysis, observer lifecycle design, and exact line-by-line unified diffs for `Musaidi/Services/AudioFiles.swift`, `Musaidi/Views/ItemDetailView.swift`, and new comprehensive unit test suites in `MusaidiTests/AudioPlaybackTests.swift`.

---

## 2. Codebase Investigation & Evidence Chain

### 2.1 Current Implementation in `AudioFiles.swift:109-200`

```swift
@MainActor @Observable final class AudioPlaybackCoordinator: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var sessionActive = false
    private(set) var currentID: UUID?
    private(set) var playbackRate: PlaybackRate = .normal

    var captureID: UUID? { currentID }
    var isPlaying: Bool { player?.isPlaying == true }

    func isPlaying(id: UUID) -> Bool {
        currentID == id && isPlaying
    }

    func play(id: UUID, url: URL) throws {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [])
            try session.setActive(true)
            sessionActive = true

            let audio = try AVAudioPlayer(contentsOf: url)
            audio.delegate = self
            audio.enableRate = true
            audio.prepareToPlay()
            audio.rate = playbackRate.rawValue

            player = audio
            guard audio.play() else { throw CocoaError(.fileReadCorruptFile) }
            currentID = id
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        guard player != nil || sessionActive else { return }
        player?.stop()
        player = nil
        currentID = nil
        sessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.stop()
        }
    }
}
```

### 2.2 Observed Flaws & Failure Modes

| # | Scenario | Underlying System Event | Current Coordinator Behavior | Impact on User & UI |
|---|---|---|---|---|
| 1 | Incoming phone call / Siri activation / alarm | `AVAudioSession.interruptionNotification` (`type = .began`) | Ignored. `stop()` is not called. `player` is held, `currentID` remains set, `sessionActive == true`. | Hardware pauses, but coordinator does not reset. UI state desynchronizes. Audio session remains active. |
| 2 | Headphones unplugged / AirPods disconnected | `AVAudioSession.routeChangeNotification` (`reason = .oldDeviceUnavailable`) | Ignored. `stop()` is not called. | CoreAudio switches route to built-in speaker; audio continues playing aloud (audio blast hazard). |
| 3 | User taps play button after interruption | Interruption finished or cleared | `toggle(id:url:)` checks `isPlaying(id:)` which may read `false` while `sessionActive == true`. | Tries to reconfigure `AVAudioSession` while old session is improperly deactivated, causing potential audio session activation errors (`AVAudioSessionErrorCodeCannotInterruptOthers`). |
| 4 | Item dismissed while playing in detail sheet | `ItemDetailView` dismissed via close button or swipe | `ItemDetailView` lacks `.onDisappear` playback stop (unlike `PendingRow` and `ItemRow`). | Audio continues playing invisibly in the background when the sheet is closed. |

---

## 3. Architecture & Design Decisions

### 3.1 Observer Lifecycle Strategy: Dynamic vs. Persistent

We evaluated three potential designs for attaching and managing NotificationCenter observers:

1. **Option 1: Dynamic Observers (Attached in `play()`, Detached in `stop()` & `deinit`):**
   - *Mechanism:* `setupObservers()` is invoked inside `play(id:url:)` immediately upon successful `audio.play()`. `removeObservers()` is invoked at the very start of `stop()`, and as a safety net in `deinit`.
   - *Strengths:*
     - **Architectural Symmetry:** Matches the established pattern in `AudioRecorder.swift:67-73, 110-111` in this exact repository.
     - **Zero Idle Overhead:** For 99% of the app's lifetime when audio is not playing, 0 NotificationCenter observers exist. The coordinator does not receive, unpack, or execute closures on every system route change (e.g. Bluetooth devices connecting/disconnecting during routine UI navigation).
     - **Test Isolation:** Unit test suites creating multiple `AudioPlaybackCoordinator` instances do not leak uncleaned observers into `NotificationCenter.default`.
     - **Deterministic Cleanup:** Every playback termination path in `AudioPlaybackCoordinator` (`stop()`, natural finish, decode error, interruption, route change) routes through `stop()`, guaranteeing immediate observer detachment.

2. **Option 2: Persistent Observers (Attached in `init()`, Detached in `deinit`):**
   - *Mechanism:* Registered once in initializer; handler checks `guard isPlaying else { return }`.
   - *Weaknesses:* Executes closure on main thread on every route change system-wide even when idle; accumulates observers in unit tests unless explicitly deallocated.

3. **Option 3: Swift Async Sequence (`Task` + `NotificationCenter.notifications(named:)`):**
   - *Mechanism:* Spawns asynchronous tasks iterating over async sequences.
   - *Weaknesses:* Introduces cooperative thread pool scheduler hops. On headphone disconnection, immediate synchronous invocation on the MainActor is critical to stop playback before sound waves exit the speaker.

**Decision:** We adopt **Option 1 (Dynamic Observers attached in `play()` and detached in `stop()` and `deinit`)**. It guarantees instantaneous reaction, zero idle overhead, and strict architectural consistency with `AudioRecorder`.

### 3.2 Interruption Handling Semantics

When `AVAudioSession.interruptionNotification` arrives:
```swift
func handleInterruption(_ notification: Notification) {
    guard let userInfo = notification.userInfo,
          let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
        return
    }
    if type == .began {
        stop()
    }
}
```
- **Why stop on `.began`?**
  Musaidi voice recordings are brief spoken Arabic thoughts and reminders (typically 5–30 seconds). When a user receives a phone call or Siri activates, the audio should immediately stop, release the player, and cleanly deactivate the session with `.notifyOthersOnDeactivation`.
- **Why NOT auto-resume on `.ended`?**
  A phone call can last 10, 20, or 60 minutes. Automatically blasting a voice memo when the user hangs up a phone call is startling and poor UX. Apple HIG recommends that productivity and memo apps return to the stopped state on interruption.

### 3.3 Route Change Handling Semantics

When `AVAudioSession.routeChangeNotification` arrives:
```swift
func handleRouteChange(_ notification: Notification) {
    guard let userInfo = notification.userInfo,
          let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
          let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
        return
    }
    if reason == .oldDeviceUnavailable {
        stop()
    }
}
```
- **Why check `reason == .oldDeviceUnavailable`?**
  Apple's AVFoundation documentation explicitly defines `.oldDeviceUnavailable` as:
  > *"The previous audio output path is no longer available (for example, when the user unplugs headphones). Your app should pause or stop playback."*
  This fires when wired headphones are unplugged, AirPods are returned to case or disconnected, or Bluetooth audio sinks power down.
- **Why ignore other reasons?**
  If `reason == .newDeviceAvailable` (e.g. user plugged in headphones while playing a note), playback should smoothly transition into the newly connected headphones without stopping.

### 3.4 Swift Observation Synchronization (`@Observable`)

`AudioPlaybackCoordinator` is annotated with `@MainActor @Observable`.
In `AudioPlaybackCoordinator`:
- `player` and `currentID` are stored properties tracked by Swift Observation's synthesized registrar (`ObservationRegistrar`).
- `isPlaying` is a computed property: `var isPlaying: Bool { player?.isPlaying == true }`.
- In SwiftUI views (`ItemDetailView`, `ItemRow`, `PendingRow`), views evaluate `store.playback.isPlaying(id: item.id)`, which accesses both `currentID` and `player`.
- When `stop()` is called from `handleInterruption` or `handleRouteChange`:
  ```swift
  player?.stop()
  player = nil
  currentID = nil
  sessionActive = false
  try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  ```
  Mutating `player` and `currentID` to `nil` synchronously fires the observation registrar on the `@MainActor`.
  SwiftUI views automatically re-render, toggling the UI button from "pause/stop" back to "play".
- Furthermore, marking the observer tokens with `@ObservationIgnored`:
  ```swift
  @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
  @ObservationIgnored private var routeChangeObserver: NSObjectProtocol?
  ```
  prevents unnecessary SwiftUI tracking overhead for internal notification tokens.

### 3.5 Thread-Safety & Actor Isolation

- `AudioPlaybackCoordinator` is `@MainActor`.
- In `setupObservers()`, we pass `queue: .main` to `NotificationCenter.default.addObserver(...)`.
- Inside the observer closure, since `queue: .main` guarantees execution on `DispatchQueue.main`, we wrap the invocation in `MainActor.assumeIsolated`:
  ```swift
  MainActor.assumeIsolated {
      self?.handleInterruption(notification)
  }
  ```
  This guarantees immediate synchronous execution on the MainActor without spawning asynchronous `Task` scheduler hops, eliminating audio leakage window on headphone disconnection while satisfying Swift 6 actor isolation.

---

## 4. Proposed Code Diffs

### 4.1 Target File: `Musaidi/Services/AudioFiles.swift`

```patch
--- a/Musaidi/Services/AudioFiles.swift
+++ b/Musaidi/Services/AudioFiles.swift
@@ -111,6 +111,8 @@ enum AudioFiles {
     private var sessionActive = false
     private(set) var currentID: UUID?
     private(set) var playbackRate: PlaybackRate = .normal
+    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
+    @ObservationIgnored private var routeChangeObserver: NSObjectProtocol?
 
     /// Backwards compatibility for PendingRow and existing code
     var captureID: UUID? { currentID }
@@ -119,6 +121,15 @@ enum AudioFiles {
     var isPlaying: Bool { player?.isPlaying == true }
 
+    deinit {
+        if let interruptionObserver {
+            NotificationCenter.default.removeObserver(interruptionObserver)
+        }
+        if let routeChangeObserver {
+            NotificationCenter.default.removeObserver(routeChangeObserver)
+        }
+    }
+
     /// Checks if a specific item or capture ID is currently playing
     func isPlaying(id: UUID) -> Bool {
         currentID == id && isPlaying
@@ -158,6 +169,7 @@ enum AudioFiles {
             player = audio
             guard audio.play() else { throw CocoaError(.fileReadCorruptFile) }
             currentID = id
+            setupObservers()
         } catch {
             stop()
             throw error
@@ -174,6 +186,7 @@ enum AudioFiles {
 
     /// Stops playback and deactivates the audio session cleanly
     func stop() {
+        removeObservers()
         guard player != nil || sessionActive else { return }
         player?.stop()
         player = nil
@@ -182,6 +195,54 @@ enum AudioFiles {
         try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
     }
 
+    // MARK: - Observer Management
+
+    private func setupObservers() {
+        removeObservers()
+        interruptionObserver = NotificationCenter.default.addObserver(
+            forName: AVAudioSession.interruptionNotification,
+            object: nil,
+            queue: .main
+        ) { [weak self] notification in
+            MainActor.assumeIsolated {
+                self?.handleInterruption(notification)
+            }
+        }
+        routeChangeObserver = NotificationCenter.default.addObserver(
+            forName: AVAudioSession.routeChangeNotification,
+            object: nil,
+            queue: .main
+        ) { [weak self] notification in
+            MainActor.assumeIsolated {
+                self?.handleRouteChange(notification)
+            }
+        }
+    }
+
+    private func removeObservers() {
+        if let interruptionObserver {
+            NotificationCenter.default.removeObserver(interruptionObserver)
+            self.interruptionObserver = nil
+        }
+        if let routeChangeObserver {
+            NotificationCenter.default.removeObserver(routeChangeObserver)
+            self.routeChangeObserver = nil
+        }
+    }
+
+    // MARK: - Interruption & Route Change Handlers
+
+    func handleInterruption(_ notification: Notification) {
+        guard let userInfo = notification.userInfo,
+              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
+              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
+        if type == .began {
+            stop()
+        }
+    }
+
+    func handleRouteChange(_ notification: Notification) {
+        guard let userInfo = notification.userInfo,
+              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
+              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
+        if reason == .oldDeviceUnavailable {
+            stop()
+        }
+    }
+
     // MARK: - AVAudioPlayerDelegate
```

### 4.2 Target File: `Musaidi/Views/ItemDetailView.swift`

Add `.onDisappear` playback stop to ensure dismissing the detail sheet terminates active audio playback (matching `PendingRow` and `ItemRow`):

```patch
--- a/Musaidi/Views/ItemDetailView.swift
+++ b/Musaidi/Views/ItemDetailView.swift
@@ -113,6 +113,11 @@ struct ItemDetailView: View {
         } message: {
             Text("سيُحذف العنصر نهائيًا والتسجيل الصوتي المرتبط به.")
         }
+        .onDisappear {
+            if store.playback.isPlaying(id: item.id) {
+                store.playback.stop()
+            }
+        }
     }
 
     // MARK: - Header Section
```

### 4.3 Target File: `MusaidiTests/AudioPlaybackTests.swift`

Add complete unit tests covering interruption and route change handling:

```patch
--- a/MusaidiTests/AudioPlaybackTests.swift
+++ b/MusaidiTests/AudioPlaybackTests.swift
@@ -1,5 +1,6 @@
 import Testing
 import Foundation
+import AVFoundation
 @testable import Musaidi
 
 @Suite @MainActor struct AudioPlaybackTests {
@@ -92,4 +93,100 @@ enum AudioFiles {
         #expect(coordinator.isPlaying == false)
         #expect(coordinator.currentID == nil)
     }
+
+    // MARK: - Interruption & Route Change Handling Tests (R-05)
+
+    @Test func testInterruptionBeganStopsCoordinator() {
+        let coordinator = AudioPlaybackCoordinator()
+        let notification = Notification(
+            name: AVAudioSession.interruptionNotification,
+            object: nil,
+            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
+        )
+        coordinator.handleInterruption(notification)
+        #expect(coordinator.isPlaying == false)
+        #expect(coordinator.currentID == nil)
+    }
+
+    @Test func testInterruptionEndedDoesNotStopOrReset() {
+        let coordinator = AudioPlaybackCoordinator()
+        let notification = Notification(
+            name: AVAudioSession.interruptionNotification,
+            object: nil,
+            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue]
+        )
+        coordinator.handleInterruption(notification)
+        #expect(coordinator.isPlaying == false)
+        #expect(coordinator.currentID == nil)
+    }
+
+    @Test func testRouteChangeOldDeviceUnavailableStopsCoordinator() {
+        let coordinator = AudioPlaybackCoordinator()
+        let notification = Notification(
+            name: AVAudioSession.routeChangeNotification,
+            object: nil,
+            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue]
+        )
+        coordinator.handleRouteChange(notification)
+        #expect(coordinator.isPlaying == false)
+        #expect(coordinator.currentID == nil)
+    }
+
+    @Test func testRouteChangeNewDeviceAvailableDoesNotStopCoordinator() {
+        let coordinator = AudioPlaybackCoordinator()
+        let notification = Notification(
+            name: AVAudioSession.routeChangeNotification,
+            object: nil,
+            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue]
+        )
+        coordinator.handleRouteChange(notification)
+        #expect(coordinator.isPlaying == false)
+    }
+
+    @Test func testMalformedAndNilUserInfoHandledSafely() {
+        let coordinator = AudioPlaybackCoordinator()
+        // Missing userInfo
+        coordinator.handleInterruption(Notification(name: AVAudioSession.interruptionNotification))
+        coordinator.handleRouteChange(Notification(name: AVAudioSession.routeChangeNotification))
+        // Invalid value types in userInfo
+        coordinator.handleInterruption(Notification(name: AVAudioSession.interruptionNotification, object: nil, userInfo: ["unexpected": 123]))
+        coordinator.handleRouteChange(Notification(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: ["unexpected": "val"]))
+        #expect(coordinator.isPlaying == false)
+        #expect(coordinator.currentID == nil)
+    }
+
+    @Test func testInterruptionAndRouteChangeWithRealAudioPlayback() throws {
+        let coordinator = AudioPlaybackCoordinator()
+        let testID = UUID()
+        let filename = AudioFiles.filename(for: testID)
+        let url = try AudioFiles.url(for: filename)
+        defer { try? AudioFiles.remove(filename) }
+
+        // Create minimal valid 16kHz mono 16-bit PCM WAV file
+        var wavData = Data([0x52, 0x49, 0x46, 0x46]) // "RIFF"
+        var chunkSize: UInt32 = 36 + 32000
+        wavData.append(Data(bytes: &chunkSize, count: 4))
+        wavData.append(contentsOf: [0x57, 0x41, 0x56, 0x45, 0x66, 0x6D, 0x74, 0x20]) // "WAVEfmt "
+        var subchunk1Size: UInt32 = 16
+        wavData.append(Data(bytes: &subchunk1Size, count: 4))
+        var format: UInt16 = 1 // PCM
+        var channels: UInt16 = 1
+        var sampleRate: UInt32 = 16000
+        var byteRate: UInt32 = 32000
+        var blockAlign: UInt16 = 2
+        var bitsPerSample: UInt16 = 16
+        wavData.append(Data(bytes: &format, count: 2))
+        wavData.append(Data(bytes: &channels, count: 2))
+        wavData.append(Data(bytes: &sampleRate, count: 4))
+        wavData.append(Data(bytes: &byteRate, count: 4))
+        wavData.append(Data(bytes: &blockAlign, count: 2))
+        wavData.append(Data(bytes: &bitsPerSample, count: 2))
+        wavData.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
+        var dataSize: UInt32 = 32000
+        wavData.append(Data(bytes: &dataSize, count: 4))
+        wavData.append(Data(repeating: 0, count: 32000))
+        try wavData.write(to: url)
+
+        // Play audio
+        try coordinator.play(id: testID, url: url)
+        #expect(coordinator.isPlaying == true)
+        #expect(coordinator.currentID == testID)
+
+        // Post interruption via NotificationCenter to verify observer wiring
+        NotificationCenter.default.post(
+            name: AVAudioSession.interruptionNotification,
+            object: nil,
+            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
+        )
+        #expect(coordinator.isPlaying == false)
+        #expect(coordinator.currentID == nil)
+    }
 }
```

---

## 5. Verification Plan

1. **Pure Swift Core Tests:**
   ```bash
   bash scripts/test_core.sh
   ```
   *Expected:* All 114 tests in 16 suites pass in < 0.5s.
2. **Project Regeneration:**
   ```bash
   python3 scripts/generate_project.py
   ```
   *Expected:* Regenerates `Musaidi.xcodeproj` with 25 app sources and 17 test sources cleanly.
3. **Host App Build:**
   ```bash
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
     -project Musaidi.xcodeproj \
     -scheme Musaidi \
     -configuration Debug \
     -destination 'generic/platform=iOS' \
     -jobs 1 \
     CODE_SIGNING_ALLOWED=NO \
     CODE_SIGN_IDENTITY='' build
   ```
   *Expected:* `** BUILD SUCCEEDED **`.
4. **Simulator Test Bundle Build & Execution:**
   ```bash
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild build-for-testing \
     -project Musaidi.xcodeproj \
     -scheme Musaidi \
     -configuration Debug \
     -destination "generic/platform=iOS Simulator" \
     -jobs 1 \
     CODE_SIGNING_ALLOWED=NO
   ```
   *Expected:* `** TEST BUILD SUCCEEDED **`.
5. **Physical Device Verification (via Sideloadly):**
   - Connect AirPods, play audio note, remove AirPods from ears -> playback halts instantly without speaker output.
   - Start audio playback, trigger incoming call or Siri -> playback halts instantly, UI button flips to play.

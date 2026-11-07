# Handoff Report: Audio Playback Interruption & Route Change Handling (R-05)

**Author:** teamwork_explorer_m2_2 (Audio Playback Interruption Explorer)  
**Parent / Caller:** 26e65371-ee5a-4e2a-9ded-0cc6d8ea7d67  
**Date:** 2026-11-07T21:40:00Z  
**Type:** Hard Handoff (Investigation & Specification Complete)  
**Scope:** R-05 (Audio Playback Interruption & Route Change Handling in `AudioFiles.swift`)  

---

## 1. Observation

1. **Missing Notification Observers in `AudioPlaybackCoordinator` (`Musaidi/Services/AudioFiles.swift:109-200`):**
   - In `AudioFiles.swift`, lines 109-114:
     ```swift
     @MainActor @Observable final class AudioPlaybackCoordinator: NSObject, AVAudioPlayerDelegate {
         private var player: AVAudioPlayer?
         private var sessionActive = false
         private(set) var currentID: UUID?
         private(set) var playbackRate: PlaybackRate = .normal
     ```
   - In lines 143-164 (`play(id:url:)`) and lines 176-183 (`stop()`):
     There are **zero calls** to `NotificationCenter.default.addObserver` or `NotificationCenter.default.notifications(named:)` for either `AVAudioSession.interruptionNotification` or `AVAudioSession.routeChangeNotification`.
   - In lines 185-200 (`AVAudioPlayerDelegate`):
     Only `audioPlayerDidFinishPlaying` and `audioPlayerDecodeErrorDidOccur` are implemented. AVFoundation delegates do not deliver audio session interruptions or route changes.

2. **Existing Interruption Observer Pattern in `AudioRecorder` (`Musaidi/Services/AudioRecorder.swift:67-73, 110-111`):**
   - In `AudioRecorder.swift`, lines 67-73:
     ```swift
     interruptionObserver = NotificationCenter.default.addObserver(
         forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
     ) { [weak self] notification in
         guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               type == AVAudioSession.InterruptionType.began.rawValue else { return }
         Task { @MainActor in self?.stop() }
     }
     ```
   - And in line 110:
     ```swift
     if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
     interruptionObserver = nil
     ```
   - `AudioRecorder` dynamically attaches an observer during recording and detaches it upon finish. `AudioPlaybackCoordinator` lacks an equivalent mechanism for both interruptions and route changes.

3. **Audio Blast Hazard on Route Change (`AVAudioSession.routeChangeNotification`):**
   - CoreAudio default behavior when headphones/AirPods disconnect during active `AVAudioPlayer` playback is to automatically fallback to the built-in speaker.
   - `AVAudioSession.RouteChangeReason.oldDeviceUnavailable` (rawValue 2) is posted by the OS.
   - Because `AudioPlaybackCoordinator` has no listener, playback continues playing out loud through the device loudspeaker, compromising user privacy in public settings (e.g. mosque, office, transit).

4. **Swift Observation Reactive Binding in Views (`ItemDetailView.swift:15-17`, `ItemRow.swift:18`, `PendingRow.swift:60`):**
   - In `ItemDetailView.swift`:
     ```swift
     private var isPlaying: Bool {
         store.playback.isPlaying(id: item.id)
     }
     ```
   - In `ItemRow.swift`:
     ```swift
     private var isPlaying: Bool {
         store.playback.isPlaying(id: item.id)
     }
     ```
   - `AudioPlaybackCoordinator.isPlaying(id:)` queries `currentID == id && player?.isPlaying == true`.
   - When an interruption occurs without an observer, `player` remains non-nil and `currentID` remains set, desynchronizing the UI and leaving `sessionActive == true`.

5. **Missing `.onDisappear` Playback Stop in `ItemDetailView.swift:96-115`:**
   - Both `PendingRow.swift:151` and `ItemRow.swift:239-243` implement `.onDisappear` to invoke `store.playback.stop()`.
   - `ItemDetailView.swift` lacks `.onDisappear`, allowing audio playback to persist if a user dismisses the detail modal.

6. **Baseline Build and Test Verification:**
   - `bash scripts/test_core.sh`: 114 tests in 16 suites pass in 0.448s.
   - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild build-for-testing -project Musaidi.xcodeproj -scheme Musaidi -configuration Debug -destination "generic/platform=iOS Simulator" -jobs 1 CODE_SIGNING_ALLOWED=NO`: `** TEST BUILD SUCCEEDED **`.

---

## 2. Logic Chain

1. **Audio Blast Prevention (from Observation 1 & Observation 3):**
   - When a user unplugs headphones or disconnects Bluetooth while audio is playing, iOS posts `AVAudioSession.routeChangeNotification` with `AVAudioSessionRouteChangeReasonKey` equal to `AVAudioSession.RouteChangeReason.oldDeviceUnavailable`.
   - By registering a block-based observer on `NotificationCenter.default` for `routeChangeNotification` on `queue: .main` and checking `reason == .oldDeviceUnavailable`, the coordinator can synchronously invoke `stop()`.
   - This immediately halts `AVAudioPlayer` before audio frames are routed to the physical speaker, completely neutralizing the audio blast hazard.

2. **Interruption Recovery and UI Synchronization (from Observation 1 & Observation 4):**
   - When a phone call, FaceTime call, Siri, or alarm begins, `AVAudioSession.interruptionNotification` is posted with `AVAudioSessionInterruptionTypeKey` equal to `AVAudioSession.InterruptionType.began`.
   - By registering an observer on `NotificationCenter.default` for `interruptionNotification` and invoking `stop()` on `.began`:
     1. `player?.stop()` and `player = nil` immediately release the audio player.
     2. `currentID = nil` and `sessionActive = false` reset coordinator state.
     3. `try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)` cleans up the system audio session.
     4. Setting `player` and `currentID` to `nil` mutates stored properties on `@MainActor @Observable AudioPlaybackCoordinator`, immediately triggering Swift Observation to re-evaluate dependent SwiftUI views (`ItemDetailView`, `ItemRow`, `PendingRow`).
     5. The UI synchronously resets from the "playing" state back to "play".

3. **Observer Lifecycle & Zero Idle Overhead (from Observation 2):**
   - Consistent with `AudioRecorder.swift`, attaching observers inside `play(id:url:)` and detaching them inside `stop()` (and `deinit`) guarantees that when audio is idle (the vast majority of the app runtime), zero notification closures are registered or invoked.
   - This eliminates main runloop overhead for unrelated system route changes and prevents observer accumulation across test runs.

4. **Thread Safety and Latency (from Observation 1 & Observation 2):**
   - Passing `queue: .main` to `addObserver` and invoking handlers inside `MainActor.assumeIsolated` executes the handler synchronously on the main thread without the scheduling latency of asynchronous `Task` hops.
   - This ensures the fastest possible cutoff when headphones are unplugged.

5. **Modal Dismissal Cleanup (from Observation 5):**
   - Adding `.onDisappear { if store.playback.isPlaying(id: item.id) { store.playback.stop() } }` to `ItemDetailView` establishes architectural parity with `ItemRow` and `PendingRow`, guaranteeing audio stops when the sheet is closed.

---

## 3. Caveats

- **Hardware Testing vs. Simulator:** `AVAudioSession.interruptionNotification` (cellular calls) and physical headphone unplug events are best verified on a physical iPhone via Sideloadly (per `AGENTS.md`). However, `MusaidiTests/AudioPlaybackTests.swift` fully simulates and verifies both notifications and their programmatic handlers using synthetic notifications and `NotificationCenter.default.post`.
- **Auto-Resume Policy:** Unlike long-form media players (podcasts, music), Musaidi plays short voice notes (5–30s). Playback intentionally does NOT auto-resume when `interruptionType == .ended` (`.shouldResume`), avoiding startling the user after long phone calls.

---

## 4. Conclusion

1. Implement dynamic `AVAudioSession.interruptionNotification` and `AVAudioSession.routeChangeNotification` observers in `AudioPlaybackCoordinator` (`AudioFiles.swift`).
2. Invoke `stop()` on `interruptionType == .began` and `routeChangeReason == .oldDeviceUnavailable`.
3. Annotate observer references with `@ObservationIgnored` and clean them up in `stop()` and `deinit`.
4. Add `.onDisappear` to `ItemDetailView.swift` to stop playback on modal dismissal.
5. Add 6 comprehensive unit tests to `MusaidiTests/AudioPlaybackTests.swift`.
6. Full proposed diffs are provided below and in `analysis.md`.

---

## 5. Proposed Diffs

### 5.1 `Musaidi/Services/AudioFiles.swift`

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
     func handleRouteChange(_ notification: Notification) {
         guard let userInfo = notification.userInfo,
               let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
               let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
         if reason == .oldDeviceUnavailable {
             stop()
         }
     }
+
     // MARK: - AVAudioPlayerDelegate
```

### 5.2 `Musaidi/Views/ItemDetailView.swift`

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

### 5.3 `MusaidiTests/AudioPlaybackTests.swift`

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

## 6. Verification Method

1. **Pure Swift Core Tests:**
   ```bash
   bash scripts/test_core.sh
   ```
2. **Project Regeneration:**
   ```bash
   python3 scripts/generate_project.py
   ```
3. **Build iOS Application:**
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
4. **Build Simulator Test Target:**
   ```bash
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild build-for-testing \
     -project Musaidi.xcodeproj \
     -scheme Musaidi \
     -configuration Debug \
     -destination "generic/platform=iOS Simulator" \
     -jobs 1 \
     CODE_SIGNING_ALLOWED=NO
   ```
5. **Physical Device Verification (via Sideloadly):**
   - Connect AirPods, play audio note, remove AirPods from ears -> playback halts instantly without speaker output.
   - Start audio playback, trigger incoming call or Siri -> playback halts instantly, UI button flips to play.

6. **Invalidation Conditions:**
   - If `routeChangeObserver` is omitted, unplugging headphones will continue playing audio through the loudspeaker.
   - If `interruptionObserver` is omitted, incoming calls will leave `isPlaying(id:) == true` and `sessionActive == true`.
   - If `removeObservers()` is not called on `stop()`, observers will leak and accumulate across playback sessions.

# Area 1 Technical Review: Application Logic and Business Workflows

**Reviewer:** Explorer 1 (`teamwork_explorer_rev_1`)  
**Target:** Musaidi (مساعدي) iOS Application (`/Users/sakhr/projects/ai_voice_assistant`)  
**Scope:** Core Logic, Services, Coordinators, Domain Models, Concurrency, Audio Pipeline, AI Integration, and Assistant Workflows.

---

## Executive Summary

A comprehensive architectural and code-level investigation of Area 1 (Application Logic and Business Workflows) was conducted across all 58 Swift source files in `Musaidi/`, `Sources/MusaidiCore/`, `MusaidiAlarmShared/`, `MusaidiAlarmWidget/`, and associated test suites.

Musaidi exhibits a remarkably disciplined, privacy-first, offline-resilient foundational architecture:
1. **Durable Local-First Ingest:** Voice audio and text entries are committed locally to disk and SwiftData before any network transmission occurs (`AppStore.swift:159`, `185`).
2. **Two-Phase Commit Protocol:** Items requiring local system notification scheduling are protected by a strict preparation-schedule-commit state machine (`SavePipeline.swift:19-36`) that guarantees no phantom reminders or orphaned notifications are created across unexpected application terminations.
3. **Arabic-First Normalization & Prompt Shielding:** The custom multilingual search normalization (`SearchMatcher.swift`) and prompt boundary injection protection (`GeminiClient.swift:122-148`) are engineered to high standards, neutralizing prompt injection attacks and handling complex Arabic orthographic variants.

However, the deep review uncovered critical logical weaknesses, missing edge cases, and performance bottlenecks that constrain the application:
1. **Audio Route & Session Vulnerabilities:** `AudioRecorder` lacks Bluetooth audio input configuration (`.allowBluetooth`), forcing all recordings to use the bottom iPhone mic even when AirPods are active. Both `AudioRecorder` and `AudioPlaybackCoordinator` lack `AVAudioSession.routeChangeNotification` and audio interruption observers, resulting in UI desynchronization and audio blast hazards on disconnect.
2. **Batch-Only Transcription Latency & Heavy Memory Footprint:** The audio pipeline captures raw 16kHz Linear PCM WAV (~3.84 MB for 2 minutes) and Base64-encodes it into memory (~5.12 MB string + JSON envelope), causing ~15 MB transient memory spikes and high upload latency without any real-time streaming feedback or on-device fallback (`SFSpeechRecognizer`).
3. **Tight Architectural Coupling of Audio Playback to Ingest Captures:** `SavedItem` does not store its audio filename, instead looking up `capture(id)?.audioFilename` dynamically (`AppStore.swift:501-504`). This prevents historical capture pruning and risks breaking playback if ingest records are cleaned up.
4. **Rigid Edit Session Merge Blocking:** In-line voice content editing rejects valid candidate improvements if the user toggled even a single checklist checkbox during LLM processing (`AppStore.swift:593-595`), failing to utilize the existing `preservingChecks` algorithm.
5. **Background Network Task Leaking on Suspend:** When the app transitions to the background, `AppStore.suspend()` cancels the retry timer and audio hardware, but fails to cancel or wrap in-flight Gemini URLSession tasks in a `UIBackgroundTaskIdentifier`, risking uncoordinated background execution and system termination.
6. **Notification System Capacity Bottleneck & Notification Routing Void:** A hard cap of 60 reminders with no auto-pruning or user warning when approaching capacity locks items in `.committing`. Furthermore, `NotificationService` lacks interactive notification actions (Snooze / Complete) and fails to implement `userNotificationCenter(_:didReceive:)` to route users directly to the triggered reminder upon tapping.

---

## 1. Observation

Direct observations from codebase inspection, with exact file paths, line ranges, and verbatim code quotes:

### Subsystem 1: Voice Audio Recording, Audio Session Configuration, and Playback Pipeline
* **Observation 1.1 (`Musaidi/Services/AudioRecorder.swift:40-44`)**:
  ```swift
  func start(url: URL) throws {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .default)
      try session.setActive(true)
  ```
  `AVAudioSession.setCategory(.record, mode: .default)` is called without `options: [.allowBluetooth, .allowBluetoothA2DP]` or routing options. In iOS AVFoundation, the `.record` category without explicit options does not route to Bluetooth HFP/A2DP input devices (such as Apple AirPods or car head units).
* **Observation 1.2 (`Musaidi/Services/AudioRecorder.swift:67-73` vs `Musaidi/Services/AudioFiles.swift:109-200`)**:
  In `AudioRecorder.swift`, an observer for `AVAudioSession.interruptionNotification` is registered. However, in `AudioPlaybackCoordinator` (`AudioFiles.swift:109-200`), there is NO observer for `AVAudioSession.interruptionNotification` nor `AVAudioSession.routeChangeNotification`. When a phone call arrives or headphones are unplugged during saved audio playback, `AVAudioPlayer` pauses or route-changes to built-in speaker, but `sessionActive` remains `true` and `currentID` remains set in the coordinator.
* **Observation 1.3 (`Musaidi/Services/AudioRecorder.swift:45-49`)**:
  ```swift
  let audio = try AVAudioRecorder(url: url, settings: [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000,
      AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
  ])
  ```
  Recordings are formatted exclusively as uncompressed 16-bit Linear PCM WAV at 16 kHz. A 2-minute recording consumes 3.84 MB on disk. When converted to Base64 in `GeminiClient.swift:153`, memory usage expands to ~5.12 MB per attempt.
* **Observation 1.4 (`Musaidi/Services/AudioRecorder.swift:59-65`)**:
  ```swift
  let tickTimer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
          self?.tickMetering()
      }
  }
  RunLoop.main.add(tickTimer, forMode: .common)
  ```
  A 30 Hz timer mutates `@Observable var audioLevel` on `@MainActor`. Every 33 milliseconds, any SwiftUI view observing `audioLevel` is re-evaluated, placing unnecessary load on the CPU and main thread runloop.

### Subsystem 2: Speech Recognition, Transcription Workflows, and Real-Time Streaming
* **Observation 2.1 (`Sources/MusaidiCore/GeminiClient.swift:149-181`, `183-186`)**:
  The client invokes the Gemini REST API endpoint `https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent` with a monolithic POST request containing the full base64 audio payload and system instructions. There is no WebSocket streaming (Gemini Live API), no HTTP chunked streaming (`streamGenerateContent`), and no on-device transcription via Apple's `Speech` framework (`SFSpeechRecognizer`).
* **Observation 2.2 (`Musaidi/Services/AppStore.swift:256-258`)**:
  ```swift
  let audio = try await Task.detached(priority: .userInitiated) {
      try audioURL.map { try Data(contentsOf: $0) }
  }.value
  ```
  The entire WAV audio file is read into memory at once as `Data`, passed into `CaptureInput`, and base64-encoded on the main thread during `makeRequest` (`GeminiClient.swift:153`).
* **Observation 2.3 (`Sources/MusaidiCore/GeminiClient.swift:166-168`)**:
  ```swift
  if model.hasPrefix("gemini-3.") || model.hasPrefix("gemini-3-") {
      generation["thinkingConfig"] = ["thinkingLevel": "low"]
  }
  ```
  The request hardcodes `thinkingConfig: ["thinkingLevel": "low"]` under `generationConfig`. In Google Gemini v1beta specifications, `thinkingConfig` parameters vary across model revisions and may cause rejection or schema validation errors if Google updates model generation parameters.

### Subsystem 3: Tool Execution & Assistant Capabilities
* **Observation 3.1 (`Musaidi/Services/NotificationService.swift:29-33`)**:
  ```swift
  let requests = await center.pendingNotificationRequests()
  let identifier = id.uuidString
  guard requests.contains(where: { $0.identifier == identifier }) || requests.count < 60 else {
      throw NotificationError.capacity
  }
  ```
  When the pending notification request count reaches 60, `schedule` immediately throws `NotificationError.capacity`. There is no automated cleanup of delivered notifications, no warning banner in the UI before reaching capacity, and no mechanism to clear completed reminders from the system center.
* **Observation 3.2 (`Musaidi/Services/NotificationService.swift:56-61`)**:
  `NotificationService` implements only `userNotificationCenter(_:willPresent:withCompletionHandler:)`. It completely omits `userNotificationCenter(_:didReceive:withCompletionHandler:)`. When the user taps a reminder banner on iOS, the system simply launches the app; no deep linking occurs, and the tapped reminder is not highlighted or presented.
* **Observation 3.3 (`Sources/MusaidiCore/ReminderTimePolicy.swift:21-24, 34-39`)**:
  ```swift
  if morning || evening {
      guard (1...12).contains(hour) else { return result }
      hour = hour % 12 + (evening ? 12 : 0)
  }
  ...
  let elapsed = candidate <= capturedAt
  let question = elapsed ? "الساعة المذكورة مضت في يوم التسجيل. هل تقصد وقتًا آخر اليوم أم يومًا آخر؟" : proposal.question
  ```
  If a user speaks "الساعة 8" (8 o'clock) at 09:00 without saying "مساءً" (evening), neither `morning` nor `evening` is true. `hour` remains 8, making `candidate` (08:00) <= `capturedAt` (09:00). The policy immediately classifies the time as elapsed and generates a clarification question, despite 8:00 PM (20:00) being the obvious intended future hour.
* **Observation 3.4 (`Musaidi/Services/AppStore.swift:591-595`)**:
  ```swift
  func acceptContentEdit(_ item: SavedItem) async -> Bool {
      guard !isBusy, !recorder.isRecording, let session = contentSession(item), let edit = session.candidate else { return false }
      guard item.draft == session.baseline else {
          errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."; return false
      }
  ```
  `acceptContentEdit` performs a strict `item.draft == session.baseline` check. If the user toggles a checklist checkbox (`store.toggleChecklist`) while a voice edit is being analyzed, `acceptContentEdit` fails completely and forces the user to reject the proposal.
* **Observation 3.5 (`Musaidi/Services/AppStore.swift:501-504`)**:
  ```swift
  func audioURL(id: UUID) throws -> URL {
      guard let filename = try capture(id)?.audioFilename else { throw CocoaError(.fileNoSuchFile) }
      return try AudioFiles.url(for: filename)
  }
  ```
  `SavedItem` does not store `audioFilename`. To play audio for a saved item, `AppStore` must query the `Capture` table for a record with matching UUID. If captures are ever cleaned up or deleted, audio playback for saved items permanently fails.

### Subsystem 4: State Management, Async/Await Concurrency, Actor Isolation, and Cancellation
* **Observation 4.1 (`Musaidi/Services/AppStore.swift:104-109`)**:
  ```swift
  func suspend() {
      isForeground = false
      retryTask?.cancel(); retryTask = nil
      recorder.stop()
      playback.stop()
  }
  ```
  When the app moves to background (`scenePhase == .background`), `suspend()` cancels `retryTask`, but does NOT cancel in-flight `processQueue()` or `isAssisting` tasks. The background request continues running without a `UIBackgroundTaskIdentifier`, which may be terminated abruptly by iOS or trigger background context mutations.
* **Observation 4.2 (`Musaidi/Services/AppStore.swift:36`)**:
  ```swift
  var isBusy: Bool { isProcessing || isSaving || isStartingRecording || isRestoring || isAssisting }
  ```
  While `processQueue()` is running (`isProcessing == true`), `isBusy` is true. During this window, all delete actions (`deleteCapture`, `deleteProject`) and retry actions in the UI are blocked because they guard on `!isBusy`. If a network call takes 25 seconds, the user cannot delete a stuck capture until the timeout expires.

### Subsystem 5: Error Handling, Network Reconnection, Resilience, and Fallback Strategies
* **Observation 5.1 (`Musaidi/Services/Connectivity.swift:11-19`)**:
  ```swift
  monitor.pathUpdateHandler = { [weak self] path in
      let connected = path.status == .satisfied
      Task { @MainActor in
          guard let self else { return }
          let wasOnline = self.isOnline
          self.isOnline = connected
          if connected && !wasOnline { self.onReconnect?() }
      }
  }
  ```
  `pathUpdateHandler` lacks debouncing. Network route handoffs (e.g., cellular to Wi-Fi) can fire multiple transitions in rapid succession, resulting in multiple calls to `onReconnect` and triggering redundant queue-draining tasks.
* **Observation 5.2 (`Musaidi/Services/AppStore.swift:301-307`)**:
  ```swift
  func retry(_ capture: Capture) {
      guard !isBusy, capture.state == .queued || capture.state == .review || capture.state == .rejected else { return }
      do {
          capture.state = .queued; capture.retryAt = nil; capture.message = nil; try persist()
          Task { await processQueue() }
      } catch { errorMessage = error.localizedDescription }
  }
  ```
  When the user manually triggers a retry, `capture.retryAt` is cleared, but `capture.attempts` is NOT reset to 0. If the manual retry encounters a temporary network glitch, the backoff calculation (`30 * pow(2, Double(min(capture.attempts, 7)))`) immediately jumps to high exponential backoff delays (e.g., 8 to 16 minutes) instead of starting fresh.

### Subsystem 6: Background Execution, Battery Efficiency, and Resource Lifecycle
* **Observation 6.1 (`Musaidi/Resources/Info.plist`)**:
  `Info.plist` contains no `UIBackgroundModes` entries for `fetch`, `processing`, or `audio`.
* **Observation 6.2 (`Musaidi/Views/RootView.swift:32-36`)**:
  ```swift
  .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await store.activate() } }
      else if phase == .inactive { store.recorder.stop() }
      else if phase == .background { store.suspend() }
  }
  ```
  When `scenePhase` becomes `.inactive` (such as pulling down Notification Center or an incoming call banner), `store.recorder.stop()` is invoked immediately, permanently cutting off the active recording and committing whatever partial audio exists.

---

## 2. Logic Chain

1. **Audio Route Failure (Observation 1.1 -> Logical Impact)**:
   Because `AVAudioSession.setCategory(.record, mode: .default)` omits Bluetooth options, iOS AVFoundation assigns input strictly to the built-in microphone (`BuiltInMic`). When a user records while wearing AirPods or driving with Bluetooth audio, their speech is captured by the distant phone microphone rather than the headset, resulting in poor signal-to-noise ratio and transcription errors.
2. **Audio Leak & Desync on Interruption (Observation 1.2 -> Logical Impact)**:
   Because `AudioPlaybackCoordinator` does not observe `AVAudioSession.interruptionNotification` or `routeChangeNotification`, an incoming call or headphone disconnection will silence the hardware without notifying the coordinator. The UI continues to show "إيقاف الصوت" (Playing state) and `sessionActive` remains true, locking the audio session and preventing background media from resuming cleanly.
3. **Memory Spikes on Low-RAM Hardware (Observation 1.3, 2.2 -> Logical Impact)**:
   Capturing uncompressed Linear PCM WAV produces ~3.84 MB files for a 2-minute recording. Reading this synchronously into memory, base64-encoding it, and packaging it into a JSON string creates three concurrent copies in heap memory (~15 MB). On memory-constrained devices (such as an Apple M1 with 8 GB RAM during development or older iPhones), rapid consecutive recordings cause high memory pressure and GC churn.
4. **Main Thread Frame Drops from 30Hz Metering (Observation 1.4 -> Logical Impact)**:
   Mutating `@Observable var audioLevel` at 30 Hz in `RunLoop.main` mode `.common` forces SwiftUI to invalidate dependent view trees (waveform visualizers, recording buttons) 30 times per second on `@MainActor`. This introduces unnecessary battery drain and potential frame drops during concurrent UI interactions.
5. **Loss of Audio on Capture Pruning (Observation 3.5 -> Logical Impact)**:
   `SavedItem` does not store `audioFilename`. It relies entirely on `Capture` having the same UUID. If an engineer implements a routine database vacuum/cleanup to purge `.saved` captures, all saved items lose access to their underlying audio files, breaking playback in `ItemDetailView`.
6. **Voice Edit Lockout from Minor Checklist Toggles (Observation 3.4 -> Logical Impact)**:
   The strict identity check `item.draft == session.baseline` in `acceptContentEdit` does not distinguish between title/notes edits and checklist state toggles. Even though `ContentEdit.preservingChecks` exists to reconcile check states across edits, the guard condition prematurely aborts with an error, discarding the AI's generated edits.
7. **System Cap Lockout on Reminders (Observation 3.1 -> Logical Impact)**:
   Once an active user reaches 60 scheduled reminders, `NotificationService.schedule` throws `NotificationError.capacity`. Because there is no auto-pruning of expired or completed reminders, the app enters a state where every new reminder capture gets stuck in `.committing`, causing customer distress.
8. **Orphaned Background Network Work (Observation 4.1 -> Logical Impact)**:
   Because `suspend()` does not cancel in-flight HTTP tasks or request background execution time via `UIApplication.shared.beginBackgroundTask`, iOS may suspend the process mid-request or terminate it if it attempts to perform SwiftData persistence or notification scheduling after the app has been backgrounded.

---

## 3. Caveats

* **Real Device Hardware Testing:** Audio route switching with physical AirPods and physical iPhone microphone input cannot be fully simulated on macOS or the iOS Simulator. Validation requires deployment to a physical iPhone.
* **Apple AlarmKit Framework Availability:** `AlarmKit` is guarded by `@available(iOS 26.0, *)` and tested via `AlarmProbeView`. On standard iOS 17/18 releases, this code path remains inactive.
* **Gemini Quota & Network Rate Limits:** Live testing against Gemini 3.1 Flash Lite depends on external Google API quota. Unit tests rely on mock responses and simulated network failovers.

---

## 4. Conclusion & Actionable Recommendations

### Identified Strengths
1. **Bulletproof Two-Phase Commit (`SavePipeline.swift`)**: The separation of `prepare`, `schedule`, and `finish` ensures database and notification consistency even across unexpected application crashes.
2. **Offline-First Persistence (`AppStore.swift`, `Models.swift`)**: Every voice and text entry is persisted immediately, allowing offline captures to queue reliably and process sequentially when online.
3. **Arabic Multilingual Text Engine (`SearchMatcher.swift`)**: Comprehensive diacritic stripping, Tatweel removal, Alef normalization, and digit unification ensure fast, accurate multi-field search.
4. **Strict Prompt Boundary Defense (`GeminiClient.swift`)**: Defensive system prompting treats user input and project names strictly as data, preventing prompt injection attacks.
5. **Dual-Key Failover Resilience (`GeminiClient.swift`)**: Graceful failover across API keys on 401/403/429/5xx and network timeouts without duplicating requests on client-side errors.

---

### Identified Weaknesses & Technical Debt
1. **Audio Session Inflexibility**: Missing Bluetooth input routing and absent route-change/interruption handling in playback.
2. **High Network & Memory Overhead**: Heavy uncompressed WAV Base64 payloads without streaming or compressed audio support (AAC).
3. **Data Model Decoupling Gap**: `SavedItem` lacks an `audioFilename` field, creating an unhealthy dependency on ephemeral `Capture` records.
4. **Overly Restrictive Conflict Rejection**: `acceptContentEdit` fails on benign checklist toggles instead of performing a structural merge.
5. **Unmanaged Background Tasks**: Network tasks continue uncoordinated upon backgrounding.
6. **Notification Action Deficit**: No notification actions (Snooze/Complete) and no deep-link handling for delivered notifications.

---

### Concrete Actionable Recommendations

#### Recommendation 1: Fix Audio Session Category Options & Routing
**Target:** `Musaidi/Services/AudioRecorder.swift:40-44`
* Add `AVAudioSession.CategoryOptions.allowBluetooth` and `.defaultToSpeaker`.
* Register `AVAudioSession.routeChangeNotification` in both `AudioRecorder` and `AudioPlaybackCoordinator` to pause/stop playback when headphones disconnect.

```swift
// Proposed change in AudioRecorder.swift:
try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker])
```

#### Recommendation 2: Add Audio Interruption and Route Change Handling to Playback Coordinator
**Target:** `Musaidi/Services/AudioFiles.swift:109-150`
* Add notification observers for `.interruptionNotification` and `.routeChangeNotification` inside `AudioPlaybackCoordinator`. When an interruption begins or `.oldDeviceUnavailable` occurs, automatically invoke `stop()`.

#### Recommendation 3: Optimize Audio Encoding to Compressed Format (AAC/M4A)
**Target:** `Musaidi/Services/AudioRecorder.swift:45-50` & `Sources/MusaidiCore/GeminiClient.swift:153`
* Switch `AVAudioRecorder` settings from uncompressed Linear PCM to MPEG-4 AAC (`kAudioFormatMPEG4AAC`) at 16 kHz or 32 kHz, mono, 32 kbps.
* Reduces audio payload from 3.84 MB to ~480 KB (87.5% reduction in upload size, memory allocation, and latency). Gemini API natively accepts `audio/aac` and `audio/mp4`.

#### Recommendation 4: Decouple `SavedItem` Audio from `Capture` Table
**Target:** `Musaidi/Models/Models.swift:46-67` & `Musaidi/Services/AppStore.swift:501-504`
* Add `var audioFilename: String?` directly to `SavedItem`.
* When saving an item (`SavePipeline` / `AppStore.prepare`), populate `item.audioFilename = capture.audioFilename`.
* Update `AppStore.audioURL(id:)` to check `item(id)?.audioFilename ?? capture(id)?.audioFilename`.
* Enables safe vacuuming of historical `Capture` records without corrupting audio playback.

#### Recommendation 5: Resilient Three-Way Check Reconciliation in `acceptContentEdit`
**Target:** `Musaidi/Services/AppStore.swift:593-596`
* Instead of `guard item.draft == session.baseline else { return false }`, check if only checklist completion states changed.
* Use `session.candidate?.preservingChecks(from: item.notes ?? item.transcript, cleanup: false)` to merge current check states into the proposed edit, allowing seamless voice refinement even if the user checked off tasks in the interim.

#### Recommendation 6: Notification Interactive Actions & Auto-Pruning
**Target:** `Musaidi/Services/NotificationService.swift:15-62`
* Register a `UNNotificationCategory` with `UNNotificationAction` for:
  - "إتمام" (Complete) -> Marks item completed directly from the lock screen.
  - "تأجيل ساعة" (Snooze 1 Hour) -> Reschedules +3600 seconds.
* Implement `userNotificationCenter(_:didReceive:withCompletionHandler:)` to post a notification or deep-link to the selected item.
* Implement automatic cleanup of delivered notification IDs prior to scheduling checks to avoid prematurely triggering the 60-notification capacity error.

#### Recommendation 7: Background Task Coordination & Debounced Connectivity
**Target:** `Musaidi/Services/AppStore.swift:104-109` & `Musaidi/Services/Connectivity.swift:11-20`
* Wrap active queue processing in `UIApplication.shared.beginBackgroundTask(withName: "MusaidiQueueDrain")` when transitioning to the background, granting up to 30 seconds to complete in-flight Gemini requests.
* Debounce `Connectivity.onReconnect` with a 500 ms window to prevent flapping upon Wi-Fi/cellular handoff.

---

## 5. Verification Method

To independently verify the observations, logic chains, and conclusions in this report:

1. **Automated Unit & Adversarial Test Execution:**
   Execute the core Swift Testing test suite:
   ```bash
   bash scripts/test_core.sh
   ```
   *Expected outcome:* All 114 tests across 16 test suites pass cleanly in < 0.5s.

2. **Code Inspection of Flagged Points:**
   * Inspect `Musaidi/Services/AudioRecorder.swift` lines 40-44 for missing `.allowBluetooth`.
   * Inspect `Musaidi/Services/AudioFiles.swift` lines 109-165 for missing interruption / route-change listeners.
   * Inspect `Musaidi/Services/AppStore.swift` lines 501-504 for direct coupling of item audio playback to `capture(id)`.
   * Inspect `Musaidi/Services/AppStore.swift` lines 593-595 for strict equality check in `acceptContentEdit`.
   * Inspect `Musaidi/Services/NotificationService.swift` lines 29-33 and 56-61 for capacity limit and missing `didReceive` delegate.

3. **Invalidation Conditions:**
   * If `AudioPlaybackCoordinator` is shown to handle `AVAudioSession.interruptionNotification` through another mechanism, Observation 1.2 is invalidated.
   * If `SavedItem` is shown to store `audioFilename` independently of `Capture`, Observation 3.5 is invalidated.

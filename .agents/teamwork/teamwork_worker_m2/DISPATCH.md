## 2026-11-07T21:45:00Z

# Worker Task: Milestone 2 — Audio, Playback & Lifecycle (R-04, R-05, R-07, R-14)

## Identity & Assignment
- Working directory: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_m2`
- Role: Milestone 2 Worker (`teamwork_worker`)
- Branch: `feature/musaidi-roadmap-improvements`
- Exclusive write ownership:
  - `Musaidi/Services/AudioRecorder.swift`
  - `Musaidi/Services/AudioFiles.swift`
  - `Musaidi/Services/AppStore.swift`
  - `Musaidi/Views/ItemDetailView.swift`
  - `Sources/MusaidiCore/GeminiClient.swift`
  - `MusaidiTests/AudioPlaybackTests.swift`
  - `MusaidiTests/PersistenceTests.swift`

## Mandatory Documents to Read First
- ORIGINAL_REQUEST path: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md`
- Master Plan: `/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md` (§1 Application logic and business workflows)
- Project Scope: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_2/PROJECT.md`
- Explorer 1 Analysis: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m2_1/analysis.md`
- Explorer 2 Analysis: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m2_2/analysis.md`
- Explorer 3 Analysis: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m2_3/analysis.md`

## Detailed Implementation Tasks

### 1. R-04: Bluetooth Mic Support (`Musaidi/Services/AudioRecorder.swift:40-44`)
- Change `AVAudioSession` category to `.playAndRecord` with options `[.allowBluetooth, .defaultToSpeaker]`:
  ```swift
  let session = AVAudioSession.sharedInstance()
  try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker])
  try session.setActive(true)
  ```

### 2. R-14: Compressed AAC/M4A Audio Recording
- In `Musaidi/Services/AudioRecorder.swift:45-51`:
  Change recording settings to MPEG-4 AAC mono, 16 kHz, 32 kbps:
  ```swift
  let settings: [String: Any] = [
      AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
      AVSampleRateKey: 16_000,
      AVNumberOfChannelsKey: 1,
      AVEncoderBitRateKey: 32_000,
      AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
  ]
  let audio = try AVAudioRecorder(url: url, settings: settings)
  ```
- In `Musaidi/Services/AudioFiles.swift`:
  - Update `AudioFiles.url(for filename: String)` to validate both `.m4a` and `.wav`:
    ```swift
    guard filename == URL(fileURLWithPath: filename).lastPathComponent,
          (filename.hasSuffix(".m4a") || filename.hasSuffix(".wav")),
          UUID(uuidString: String(filename.dropLast(4))) != nil else {
        throw CocoaError(.fileReadInvalidFileName)
    }
    return try directory().appendingPathComponent(filename)
    ```
  - Update `AudioFiles.filename(for id: UUID)`:
    ```swift
    static func filename(for id: UUID) -> String {
        "\(id.uuidString).m4a"
    }
    ```
  - Update `AudioFiles.url(id: UUID)` for backward-compatible fallback:
    ```swift
    static func url(id: UUID) throws -> URL {
        let m4aURL = try url(for: "\(id.uuidString).m4a")
        if FileManager.default.fileExists(atPath: m4aURL.path) {
            return m4aURL
        }
        let wavURL = try url(for: "\(id.uuidString).wav")
        if FileManager.default.fileExists(atPath: wavURL.path) {
            return wavURL
        }
        return m4aURL
    }
    ```
- In `Sources/MusaidiCore/GeminiClient.swift`:
  - Extend `CaptureInput` with optional `audioMimeType: String? = nil`.
  - In `requestBody(input:systemPrompt:)`: determine MIME type:
    ```swift
    let mimeType = input.audioMimeType ?? (
        data.starts(with: [0x52, 0x49, 0x46, 0x46]) ? "audio/wav" : "audio/m4a"
    )
    ```
    This automatically formats `.m4a` as `"audio/m4a"` while keeping existing unit tests (which send dummy WAV or unspecified data) 100% passing.
- In `Musaidi/Services/AppStore.swift`:
  - When creating `CaptureInput`, pass `audioMimeType: capture.audioFilename.hasSuffix(".m4a") ? "audio/m4a" : "audio/wav"`.

### 3. R-05: Audio Playback Interruption & Route Change Handling
- In `Musaidi/Services/AudioFiles.swift:109-200`:
  - In `AudioPlaybackCoordinator`, add:
    ```swift
    private var interruptionObserver: Any?
    private var routeChangeObserver: Any?
    ```
  - In `play(id:url:)`, attach dynamic observers for `AVAudioSession.interruptionNotification` and `AVAudioSession.routeChangeNotification`:
    ```swift
    interruptionObserver = NotificationCenter.default.addObserver(
        forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { [weak self] notification in
        guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              type == AVAudioSession.InterruptionType.began.rawValue else { return }
        self?.stop()
    }

    routeChangeObserver = NotificationCenter.default.addObserver(
        forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
    ) { [weak self] notification in
        guard let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              reasonValue == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
        self?.stop()
    }
    ```
  - In `stop()`, remove both observers and set to `nil`.
  - In `deinit`, remove observers if non-nil.
- In `Musaidi/Views/ItemDetailView.swift`:
  - Add `.onDisappear { store.playback.stop() }`.
- Create unit tests in `MusaidiTests/AudioPlaybackTests.swift` verifying interruption handling and route-change notifications.

### 4. R-07: Background Task Protection for Queue Processing
- In `Musaidi/Services/AppStore.swift`:
  - Introduce `BackgroundTaskManaging` protocol with default `ApplicationBackgroundTaskManager`:
    ```swift
    public protocol BackgroundTaskManaging: Sendable {
        func beginBackgroundTask(name: String?, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier
        func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier)
    }
    ```
  - Provide a test-friendly default so headless tests run with mock/noop task manager.
  - In `processQueue()`, wrap execution in `backgroundTaskManager.beginBackgroundTask(name: "Musaidi.ProcessQueue")` and ensure `defer { backgroundTaskManager.endBackgroundTask(id) }`.
  - On expiration handler, mark a flag to break the queue loop cleanly.
- Add unit tests in `MusaidiTests/PersistenceTests.swift` or dedicated test verifying background task begin/end lifecycle.

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Verification Requirements
You MUST run the following build and test commands and record their exit codes and outputs in `handoff.md`:
1. Core tests:
   `bash scripts/test_core.sh`
2. Regenerate Xcode project if new test files added:
   `python3 scripts/generate_project.py`
3. Simulator tests:
   `DEVICE_ID=$(DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl list devices available | grep "iPhone 17 Pro (" | head -1 | sed -E 's/.*\(([A-F0-9-]+)\).*/\1/')`
   `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl boot "$DEVICE_ID"`
   `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project Musaidi.xcodeproj -scheme Musaidi -configuration Debug -destination "platform=iOS Simulator,id=$DEVICE_ID" -only-testing:MusaidiTests/DesignSystemAndThemeTests -only-testing:MusaidiTests/HapticsTests -only-testing:MusaidiTests/PersistenceTests -only-testing:MusaidiTests/AudioPlaybackTests -jobs 1 -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO`
   `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl shutdown "$DEVICE_ID"`
4. Release IPA check:
   `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/build_ipa.sh`
5. Git commit:
   `git commit -am "feat(m2): implement Bluetooth mic (R-04), AAC/M4A compression (R-14), playback interruption handling (R-05), and background task protection (R-07)"`

Follow all AGENTS.md rules: Apple M1 8GB RAM, sequential `-jobs 1`, shut down simulator immediately after testing.
Write your complete report to `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_m2/handoff.md` and send a message when done.

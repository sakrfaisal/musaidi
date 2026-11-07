# Musaidi (مساعدي) — Codebase Architecture & Core Services Survey

**Date:** November 1, 2026  
**Investigator:** Teamwork Explorer Subagent  
**Scope:** Authoritative architecture, core services, audio pipelines, AI integration, persistence, concurrency, and tooling.  
**Hardware Profile:** Apple Silicon M1 (8 GB RAM) — Resource-conscious, read-only analysis.

---

## 1. Executive Summary & High-Level System Architecture

**Musaidi (مساعدي)** is a native iOS voice-first personal capture assistant built using **SwiftUI**, **SwiftData**, and Apple's native multimedia and notification frameworks, targeting **iOS 17.0+**.

### Core Philosophy
1. **Zero External Dependencies:** Built entirely with standard Apple SDKs (`Foundation`, `SwiftUI`, `SwiftData`, `AVFoundation`, `UserNotifications`, `Network`, `Observation`) and standard Swift concurrency. No CocoaPods, no Carthage, and no external Swift Package Manager packages.
2. **Store-and-Forward Capture Pipeline:** Offline-first resilience. All user speech or text input is durably written to local storage (`SwiftData` and file system) *before* any network dispatch to Google Gemini.
3. **Deterministic Single-Item Boundary:** Explicitly restricted to capturing one atomic item per interaction (a Reminder, an Idea, or a Note). Multi-item inputs are detected and rejected semantically.
4. **Two-Phase Durable Commit (`SavePipeline`):** Reminders require both local database preparation and successful local system notification scheduling before a transaction is marked finished.
5. **Arabic-First Native Experience:** Complete RTL layout direction, Gregorian calendar with localized Arabic formatting, and standard Western Arabic numerals (`0-9`) via `ar_SA@numbers=latn`.

```
┌────────────────────────────────────────────────────────────────────────┐
│                        SwiftUI Presentation Layer                      │
│   RootView (TabView: Home, Reminders, Library, Settings)               │
│   Sheets: ItemEditor, ProjectsView | Custom Components: PendingRow     │
└────────────────────────────────────┬───────────────────────────────────┘
                                     │ @Environment(AppStore.self)
                                     ▼
┌────────────────────────────────────────────────────────────────────────┐
│               AppStore (MainActor, Observable Coordinator)             │
│   • Captures & Items state management    • Audio recording/playback    │
│   • Offline FIFO queue worker           • Connectivity monitoring      │
│   • Background retry coordinator         • Error & success dispatch    │
└──────────────┬─────────────────────┬──────────────────┬────────────────┘
               │                     │                  │
        (ModelContext)         (AVFoundation)    (UserNotifications)
               ▼                     ▼                  ▼
┌───────────────────────┐ ┌──────────────────┐ ┌─────────────────────────┐
│       SwiftData       │ │  AudioRecorder   │ │   NotificationService   │
│  • Capture            │ │  (AVAudioRecord) │ │  (UNUserNotification    │
│  • SavedItem          │ │  AudioPlayback   │ │   CenterDelegate)       │
│  • Project            │ │  (AVAudioPlayer) │ │  • 60 reminder limit    │
└───────────────────────┘ └──────────────────┘ └─────────────────────────┘
               ▲
               │ SavePipeline.save()
┌──────────────┴─────────────────────────────────────────────────────────┐
│               MusaidiCore (Independent Swift Package)                  │
│   • Proposal / ItemDraft models        • ProposalValidator logic       │
│   • GeminiClient (REST generateContent)• Multi-key failover & backoff  │
└────────────────────────────────────┬───────────────────────────────────┘
                                     │ HTTPS REST / URLSession
                                     ▼
┌────────────────────────────────────────────────────────────────────────┐
│                     Google Gemini REST API                             │
│   • Model: gemini-3.1-flash-lite       • Structured JSON Schema        │
│   • Low thinking level                 • Dual-key fallback support     │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Codebase Structure & Directory Layout

The workspace is organized into a clean multi-module architecture:

```
/Users/sakhr/projects/ai_voice_assistant/
├── Musaidi/                           # Main iOS Application Target
│   ├── App/
│   │   ├── Config.swift               # Personal API keys & model configuration (Git ignored)
│   │   ├── Config.swift.example       # Template for API keys
│   │   └── MusaidiApp.swift           # App entry point, SwiftData container, AppStorage
│   ├── Models/
│   │   └── Models.swift               # SwiftData schemas: Capture, SavedItem, Project
│   ├── Resources/
│   │   ├── Assets.xcassets            # App icon asset catalog (1024x1024)
│   │   ├── Info.plist                 # Bundle metadata, microphone usage permission
│   │   └── ar.lproj/
│   │       └── InfoPlist.strings      # Localized app display name ("مساعدي")
│   ├── Services/
│   │   ├── AppStore.swift             # Central business logic coordinator (@Observable)
│   │   ├── AudioFiles.swift           # File system manager for .wav files in Application Support
│   │   ├── AudioRecorder.swift        # AVAudioRecorder wrapper with 16kHz PCM settings
│   │   ├── Connectivity.swift         # NWPathMonitor network state observer
│   │   └── NotificationService.swift  # UNUserNotificationCenter scheduler & reconciler
│   └── Views/
│       ├── HomeView.swift             # Main capture screen (mic button, text field, pending, recent)
│       ├── ItemEditor.swift           # Review & edit sheet (kind, title, date picker, projects)
│       ├── ItemRow.swift              # List row presentation for SavedItem with snooze & complete
│       ├── LibraryView.swift          # Ideas and notes grouped by project
│       ├── PendingRow.swift           # Pending capture card with playback & action buttons
│       ├── ProjectsView.swift         # Project management sheet (add, delete, view count)
│       ├── RemindersView.swift        # Reminders list (segmented by active / completed)
│       ├── RootView.swift             # TabView shell, error alerts, scenePhase handling
│       ├── SettingsView.swift         # Appearance (system/light/dark), language, info
│       └── Theme.swift                # Design system colors, fonts, date formatting, cards
│
├── Sources/
│   └── MusaidiCore/                   # Pure Swift Domain & Infrastructure Library
│       ├── GeminiClient.swift         # URLSession REST client for Gemini generateContent
│       ├── Proposal.swift             # Decodable models, JSON schema validation, date parsing
│       └── SavePipeline.swift         # Two-phase commit protocol (ItemRepository, ReminderScheduling)
│
├── MusaidiTests/
│   └── PersistenceTests.swift         # Swift Testing suite for AppStore and SwiftData integration
│
├── Tests/
│   └── MusaidiCoreTests/
│       ├── GeminiClientTests.swift    # Request serialization, system prompt, headers verification
│       ├── GeminiFailoverTests.swift  # URLProtocol mock tests for timeouts, status codes, failover
│       ├── ProposalTests.swift        # JSON boundaries, multiple items rejection, date edge cases
│       └── SavePipelineTests.swift    # Transactional rollback and scheduling race verification
│
├── Musaidi.xcodeproj/                 # Xcode project generated via custom Python script
│   ├── project.pbxproj                # PBX definitions (iOS 17.0, arm64, single job)
│   └── xcshareddata/xcschemes/
│       └── Musaidi.xcscheme           # Shared build/test scheme (parallel tests disabled)
│
├── Package.swift                      # SwiftPM manifest for MusaidiCore library
├── scripts/
│   ├── build_ipa.sh                   # Headless release build & unsigned IPA packager
│   ├── generate_project.py            # Reproducible Xcode project generator without third-party tools
│   ├── probe_gemini.swift             # CLI verification tool for live Gemini API calls
│   └── test_core.sh                   # Fast isolated test runner for MusaidiCore
└── docs/                              # Comprehensive documentation
    ├── acceptance.md                  # Physical device verification checklist
    ├── design.md                      # UI/UX design specifications
    └── verification.md                # Test logs and model verification history
```

---

## 3. Architectural Patterns & State Management

### 3.1 Architecture Paradigm
The application employs an **Unidirectional Data Flow / Observable Store Pattern** combined with **Clean Architecture Ports and Adapters**:
- **Domain Layer (`MusaidiCore`):** Completely decoupled from SwiftUI, UIKit, and SwiftData. It defines pure models (`Proposal`, `ItemDraft`, `ItemKind`), validation rules (`ProposalValidator`), protocols (`ItemRepository`, `ReminderScheduling`), and the network client (`GeminiClient`).
- **Application Store (`AppStore`):** Lives in the application target as a `@MainActor @Observable final class`. It implements `ItemRepository`, owns the SwiftData `ModelContext`, and coordinates services (`AudioRecorder`, `AudioPlaybackCoordinator`, `Connectivity`, `NotificationService`).
- **View Layer (`SwiftUI`):** Views read state directly from `AppStore` injected via `.environment(store)` and use SwiftData's `@Query` macros for reactive database rendering. View actions dispatch directly to store methods (`store.submit()`, `store.toggleRecording()`, `store.save()`, `store.complete()`).

### 3.2 State Machine of a Capture
Every input (voice recording or typed text) is tracked through an explicit discrete lifecycle via `CaptureState`:

```
                 ┌───────────────┐
                 │   recording   │  (User speaking, mic active)
                 └───────┬───────┘
                         │ User stops / 120s limit reached
                         ▼
                 ┌───────────────┐
                 │    queued     │  (Durable in SwiftData; waiting for worker)
                 └───────┬───────┘
                         │ Worker picks up next queued item
                         ▼
                 ┌───────────────┐
                 │  processing   │  (Gemini REST request in flight)
                 └───────┬───────┘
          ┌──────────────┴──────────────┐
          │                             │
    (Single item)                 (Multiple items)
          │                             │
          ▼                             ▼
┌───────────────────┐         ┌───────────────────┐
│      review       │         │     rejected      │
│ (Needs user input │         │ ("فيه أكثر من     │
│  or auto-commit)  │         │  عنصر، سجّل كل    │
└─────────┬─────────┘         │  واحد لحاله")     │
          │                   └───────────────────┘
          │ Assessment passes (conf >= 0.85, known project, future due)
          │ OR user taps "حفظ بعد المراجعة"
          ▼
┌───────────────────┐
│    committing     │  (SavedItem prepared; scheduling notification)
└─────────┬─────────┘
          │ Notification scheduled & ModelContext saved
          ▼
┌───────────────────┐
│       saved       │  (Item isReady = true; displayed in recent/library)
└───────────────────┘
```

### 3.3 Two-Phase Commit Pipeline (`SavePipeline`)
To guarantee consistency between the database and the iOS notification subsystem, `SavePipeline.save()` implements a two-phase transactional sequence:
1. **Validate:** `ProposalValidator.validateForSave(draft, projects: projects, now: now)` checks non-empty title/transcript, valid project, and future due dates for reminders.
2. **Prepare:** `repository.prepare(id: id, draft: draft)` writes the uncommitted record (`isReady = false`) to SwiftData with state `.committing`.
3. **Cancel Stale Notification:** `scheduler.cancel(id: id)` clears any existing pending notification for this UUID.
4. **Schedule:** If the item is a reminder, `try await scheduler.schedule(id: id, title: draft.title, due: due)` registers the notification with `UNUserNotificationCenter`.
5. **Finish:** `repository.finish(id: id)` sets `isReady = true` and updates capture state to `.saved`.
6. **Rollback on Error:** If notification scheduling fails (e.g. user denied permissions or hit the 60-reminder limit), the notification is cancelled, the error is persisted, and `isReady` remains `false`.

### 3.4 Presentation Layer & Design System
- **RTL Enforcement:** In `MusaidiApp.swift`, `.environment(\.layoutDirection, .rightToLeft)` enforces right-to-left layout across all views, sheets, and alerts.
- **Numerals & Localization:** In `Theme.swift`, `Theme.locale = Locale(identifier: "ar_SA@numbers=latn")` ensures standard Latin digits (`0-9`) are rendered across Arabic strings, timers, and dates.
- **Theme Palette:** Semantic tokens with automatic light/dark adaptation:
  - `Theme.ink`: Primary text (`#19353E` light / `#E5F0F3` dark).
  - `Theme.blue`: Brand teal accent (`#146477` light / `#79CDDE` dark).
  - `Theme.action`: Button contrast color (`Color(red: 0.06, green: 0.35, blue: 0.42)`).
  - `Theme.background`: View background (`#F0F5F7` light / `#101D24` dark).
  - `Theme.surface`: Card surface (`#FFFFFF` light / `#1B2B34` dark).
  - `Theme.border`: Subtle outline (`#D9E5EA` light / `#344A57` dark).
  - `Theme.success`: Confirmed status green (`#23734F` light / `#80D6A7` dark).
  - `Theme.warning`: Overdue status amber (`#985000` light / `#FFC06E` dark).
- **Accessibility:** Uses `ScaledMetric` for icons, dynamic layout adaptation (`actionLayout` switches between `HStack` and `VStack` on large accessibility text sizes), headers marked with `.accessibilityAddTraits(.isHeader)`, and VoiceOver labels on icon buttons.

---

## 4. Audio Pipelines & Hardware Integration

### 4.1 Audio Recording (`AudioRecorder.swift`)
- **Engine Selection:** Uses Apple's standard `AVAudioRecorder` rather than `AVAudioEngine`. This provides reliable, low-overhead file writing with minimal CPU and memory impact.
- **Audio Format Specification:**
  - Format ID: `kAudioFormatLinearPCM`
  - Sample Rate: `16,000 Hz` (16 kHz)
  - Number of Channels: `1` (Mono)
  - Bit Depth: `16-bit`
  - Endianness: Little-endian (`AVLinearPCMIsBigEndianKey: false`)
  - Float representation: Integer PCM (`AVLinearPCMIsFloatKey: false`)
  - File Container: Standard RIFF `.wav`
  - Data Rate: 32,000 bytes/sec (~1.92 MB per minute, max ~3.84 MB for 2 minutes).
- **Audio Session Configuration:**
  ```swift
  let session = AVAudioSession.sharedInstance()
  try session.setCategory(.record, mode: .default)
  try session.setActive(true)
  ```
- **Duration Enforcement:** Enforced at the driver level via `recorder.record(forDuration: 120)` (hard limit: 2 minutes).
- **Interruption Handling:** Observes `AVAudioSession.interruptionNotification`. Only reacts when `AVAudioSessionInterruptionTypeKey == .began`, automatically stopping and preserving the recorded buffer.
- **Clean Deactivation:** On completion, interruption, or failure, deactivates the session using `session.setActive(false, options: .notifyOthersOnDeactivation)` so background apps (music, podcasts) can immediately resume.
- **Validation Guard:** Records smaller than 16,044 bytes (~0.5 seconds of PCM + header) are discarded to prevent sending empty files.

### 4.2 Audio Streaming & Voice Activity Detection (VAD)
- **Streaming Pipeline:** **None.** The app does *not* stream audio chunks in real-time over WebSockets. It records the entire file locally first, closes the file, and then uploads it in a single HTTP POST request.
- **Voice Activity Detection (VAD):** **None.** There is no on-device speech detection, silence detection, or automatic stop-on-silence. The user manually taps the record button to start and stop, or waits for the 120-second timeout.

### 4.3 Audio Playback (`AudioPlaybackCoordinator` in `PendingRow.swift`)
- **Engine Selection:** Implemented using `AVAudioPlayer` with delegate callbacks.
- **Audio Session Category:** Switches session category to `.playback` during active playback.
- **Single Active Playback:** Stops any currently playing audio before starting a new track.
- **Cleanup:** Automatically deactivates the audio session with `.notifyOthersOnDeactivation` when playback completes, fails, or is stopped.

### 4.4 File Storage & Data Protection (`AudioFiles.swift`)
- Audio recordings are saved in `Application Support/Recordings/<UUID>.wav`.
- File names are strictly restricted to `<UUID>.wav` to eliminate path traversal vulnerabilities.
- Folders are created with `FileProtectionType.completeUntilFirstUserAuthentication`.
- Lifetime: An audio recording remains linked to its item until the user explicitly deletes the item or capture, at which point `AudioFiles.remove(filename)` purges the file.

---

## 5. AI / LLM Integration

### 5.1 Communication Protocol & Model Selection
- **API Target:** **Google Gemini REST API (`generateContent`)**:
  `https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent`
- **SDK Usage:** **Custom native implementation (`GeminiClient.swift`)** using standard `URLSession`. Does *not* import the Google GenAI SDK or any third-party framework.
- **Gemini Live API:** **Not used.** There are no WebSocket connections, bidirectional streaming, or ephemeral tokens.
- **Configured Model:** Default model in `Config.swift` is **`gemini-3.1-flash-lite`**.
  - Supports multimodal input (inline audio `audio/wav` and text).
  - Fast inference with low token latency.
  - Included in Google's free tier.
- **Thinking Configuration:** For `gemini-3.*` models, explicitly configures `thinkingConfig: ["thinkingLevel": "low"]` and strips out any reasoning candidate parts marked `thought: true`.

### 5.2 Structured Schema Enforcement
The model output is strictly constrained to a JSON object conforming to an exact schema:
```json
{
  "type": "OBJECT",
  "properties": {
    "transcript": { "type": "STRING" },
    "type": { "type": "STRING", "enum": ["reminder", "idea", "note"] },
    "title": { "type": "STRING" },
    "project": { "type": "STRING", "nullable": true },
    "due": { "type": "STRING", "nullable": true },
    "confidence": { "type": "NUMBER" },
    "question": { "type": "STRING", "nullable": true }
  },
  "required": ["transcript", "type", "title", "project", "due", "confidence", "question"]
}
```
`Proposal.decode(data)` enforces:
- Exact 7 keys (no wrapper objects, no `items` arrays, no extra keys).
- Strict string lengths (`title` <= 300 chars, `transcript` <= 20,000 chars, `project` <= 100 chars).
- Valid confidence range (`0.0 ... 1.0`).

### 5.3 System Prompt & Context Grounding
The prompt instructs the model:
1. **Single-Item Invariant:** "تسجيل واحد = عنصر واحد" (One recording = one item). If multiple independent tasks/items are detected, the model *must* return `question: "MULTIPLE_ITEMS"`, `confidence: 0`, and `due: null`.
2. **Temporal Anchoring:** The prompt passes:
   - Processing time (`now`) in ISO-8601.
   - Original recording capture time (`capturedAt`).
   - Recording timezone (`timeZoneID`).
   - Device timezone (`TimeZone.current.identifier`).
   Relative phrases ("غدًا", "بعد ساعتين") are explicitly anchored to `capturedAt`, preserving intent even if processing is delayed due to network outages.
3. **Project Scoping:** Known project names are injected as a JSON array (`projectJSON`). If the user references an unknown project, the model returns it as a string for manual user confirmation rather than auto-creating it.

### 5.4 Multi-Key Failover & Resilient Retry Mechanism
- **Dual API Key Support:** `Config.swift` supports `geminiAPIKey` and `geminiBackupAPIKey`.
- **Sequential Fallback:** If the primary key fails with a retryable status (HTTP 401, 403, 408, 429, 5xx except 501, or URLError timeouts/lost connection), the client waits 1 second and retries with the backup key.
- **Non-Fallback Conditions:** Semantic rejections (`MULTIPLE_ITEMS`), schema parsing errors, and malformed inputs do *not* fail over to the backup key.
- **Request Deadline:** Each attempt is bounded by `attemptTimeout` (default: 25 seconds) using a racing `withThrowingTaskGroup`.
- **Exponential Backoff:** If both keys fail or network is unavailable, the capture remains in `.queued` state with a persisted `retryAt` timestamp calculated as:
  $$\text{delay} = \min(3600, 30 \times 2^{\min(\text{attempts}, 7)}) \text{ seconds}$$

---

## 6. Persistence & Data Models

### 6.1 SwiftData Configuration
- **Model Container:** Initialized in `MusaidiApp.swift`:
  ```swift
  let schema = Schema([Capture.self, SavedItem.self, Project.self])
  let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
  let container = try ModelContainer(for: schema, configurations: [configuration])
  ```
- **CloudKit:** Explicitly disabled (`cloudKitDatabase: .none`).
- **Autosave:** Disabled (`context.autosaveEnabled = false`). All writes are explicitly committed via `AppStore.persist()`, which performs `context.rollback()` on failure.

### 6.2 Entity Specifications

#### `Capture`
Represents an inbound interaction attempt:
- `id: UUID` (Primary Key, unique)
- `createdAt: Date`
- `timeZoneID: String`
- `text: String?` (if typed)
- `audioFilename: String?` (if recorded, e.g. `<UUID>.wav`)
- `stateRaw: String` (mapped to `CaptureState`)
- `proposalData: Data?` (cached raw JSON from Gemini)
- `message: String?` (system status, error description, or validation questions)
- `attempts: Int` (network attempt count)
- `retryAt: Date?` (next scheduled automatic retry)

#### `SavedItem`
Represents a confirmed item in the user's personal database:
- `id: UUID` (Matches originating `Capture.id`)
- `createdAt: Date` (Inherited from the original capture date)
- `transcript: String` (Complete verbatim transcription or original text)
- `kindRaw: String` (Mapped to `ItemKind`: `reminder`, `idea`, `note`)
- `title: String` (Summary title)
- `project: String?` (Optional linked project name)
- `due: Date?` (Mandatory for reminders, nil for ideas/notes)
- `completedAt: Date?` (Timestamp when reminder marked completed)
- `isReady: Bool` (Set to true only after two-phase commit succeeds)

#### `Project`
Represents a category / bucket:
- `name: String` (Primary Key, unique)
- `createdAt: Date`
*Note:* Deleting a project retains its items by reassigning their `project` property to `nil` ("بدون مشروع").

### 6.3 Preferences & Secrets Storage
- **UI Preferences:** Handled via `@AppStorage("appAppearance")` storing `AppAppearance` (`system`, `light`, `dark`).
- **API Keys:** Currently stored as compile-time string constants in `Musaidi/App/Config.swift`. Not stored in iOS Keychain. (Documented as intentional for personal single-user Sideloadly builds).

---

## 7. Concurrency Model & Lifecycle Reliability

### 7.1 Thread Safety & MainActor Architecture
- The entire presentation layer, `AppStore`, `AudioRecorder`, `AudioPlaybackCoordinator`, `NotificationService`, and `SavePipeline` are isolated to `@MainActor`.
- Cross-actor boundaries:
  - Heavy file reads are offloaded to background threads:
    ```swift
    let audio = try await Task.detached(priority: .userInitiated) {
        try audioURL.map { try Data(contentsOf: $0) }
    }.value
    ```
  - Network monitoring callbacks (`NWPathMonitor.pathUpdateHandler`) dispatch back to `@MainActor` via `Task { @MainActor in ... }`.
  - Nonisolated delegate callbacks from `AVAudioRecorderDelegate` and `AVAudioPlayerDelegate` safely hand off state back to `@MainActor`.

### 7.2 Application Lifecycle Management
`RootView` monitors `scenePhase`:
- `.active`: Triggers `store.activate()`. This cleans up dangling `.processing` states (resets to `.queued`), finishes pending deletions, recovers interrupted two-phase commits (`.committing`), reconciles scheduled notifications against the database, drains the queue if online, and schedules the retry task.
- `.inactive`: Calls `store.recorder.stop()` to ensure audio files are finalized before the app loses active state.
- `.background`: Calls `store.suspend()`. Cancels the background retry task, stops audio recording, stops playback, and prevents starting new network requests while suspended.

---

## 8. External Dependencies, Tooling & Environment Constraints

| Parameter | Specification |
|---|---|
| **External Dependencies** | **0** (Zero third-party pods, packages, or frameworks) |
| **Minimum iOS Target** | **iOS 17.0+** (`IPHONEOS_DEPLOYMENT_TARGET = "17.0"`) |
| **Minimum macOS Target** | **macOS 14.0+** (for `MusaidiCore` SPM package) |
| **Swift Tools Version** | **5.9+** (Swift 5.0 compatibility mode in project settings) |
| **Xcode Version** | Xcode 16.0+ |
| **Build Machine Constraints** | Apple Silicon M1 (8 GB RAM) |
| **Compiler Concurrency** | Restricted to single-job builds (`-jobs 1`), serial tests (`parallel-testing-enabled NO`) |
| **Packaging & Distribution** | Custom bash script `scripts/build_ipa.sh` builds unsigned `.ipa` for Sideloadly / SideStore |
| **Project Generator** | Custom Python script `scripts/generate_project.py` builds `Musaidi.xcodeproj` deterministically |

---

## 9. UI/UX Enhancement Opportunities & Technical Readiness

Based on the architectural survey, the codebase is remarkably clean, robust, and well-tested, providing a solid foundation for UI/UX improvements:

### Current UX Capabilities
- Intuitive central recording button with elapsed timer.
- In-place text input field with multiline expansion (`lineLimit(2...5)`).
- Instant offline feedback: items immediately enter a "بانتظار المعالجة" (Pending) list with audio playback capability.
- Multi-item warning banner when complex sentences are dictated.
- Clear review/edit sheet (`ItemEditor`) with conflict resolution.

### High-Impact Opportunities for Enhancement
1. **Audio Feedback & Visualizer:**
   - Currently, `AudioRecorder` uses a simple timer. Adding live audio level metering (`recorder.isMeteringEnabled = true`, `recorder.averagePower(forChannel: 0)`) can drive a subtle, dynamic waveform or pulse animation around the recording button.
2. **Haptic Feedback:**
   - Adding subtle `UIImpactFeedbackGenerator` pulses on record start/stop, item submission, and swipe actions would significantly elevate tactile polish.
3. **Quick-Action Chips & Suggestions:**
   - On the Home screen, providing quick suggestion pills (e.g., "تذكير غدًا", "فكرة جديدة") or recent projects chips above the text field.
4. **Interactive Swipe Actions & Batching:**
   - In `RemindersView` and `LibraryView`, implementing standard iOS `.swipeActions` for quick complete, snooze (e.g. +1 hour / tonight / tomorrow), and delete.
5. **Item Details & Rich Previews:**
   - Expanding `ItemRow` to allow viewing the full transcript, playback of original audio for saved items (the audio file is already retained on disk), and copy-to-clipboard actions.
6. **Search & Filter:**
   - Adding a `.searchable` modifier to `RemindersView` and `LibraryView` to filter items across titles, transcripts, and projects.

---

## 10. Architectural Verification & Reference Index

| Target / Component | Primary Source File | Key Responsibilities |
|---|---|---|
| **App Entry Point** | `Musaidi/App/MusaidiApp.swift` | Container init, layout direction, AppStorage |
| **Config & Secrets** | `Musaidi/App/Config.swift` | API keys, model name, timeout |
| **Data Models** | `Musaidi/Models/Models.swift` | SwiftData `@Model` classes (`Capture`, `SavedItem`, `Project`) |
| **App State Coordinator**| `Musaidi/Services/AppStore.swift` | Queue worker, SwiftData CRUD, recording integration |
| **Audio Recording** | `Musaidi/Services/AudioRecorder.swift` | `AVAudioRecorder`, 16kHz PCM, session lifecycle |
| **Audio File Storage** | `Musaidi/Services/AudioFiles.swift` | Sandboxed file I/O in Application Support |
| **Notification Engine** | `Musaidi/Services/NotificationService.swift`| `UNUserNotificationCenter`, 60-item limit, reconciliation |
| **Network Monitor** | `Musaidi/Services/Connectivity.swift` | `NWPathMonitor` wrapper |
| **Gemini Client** | `Sources/MusaidiCore/GeminiClient.swift` | Native REST client, multi-key fallback, timeout racing |
| **Domain Logic** | `Sources/MusaidiCore/Proposal.swift` | JSON schema parsing, date validation, multi-item rejection |
| **Transactional Commit**| `Sources/MusaidiCore/SavePipeline.swift` | Two-phase commit protocol |
| **Design System** | `Musaidi/Views/Theme.swift` | Colors, fonts, Gregorian Arabic dates |
| **Main Views** | `Musaidi/Views/*.swift` | SwiftUI views: Home, Reminders, Library, Settings, Editor |

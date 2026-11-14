# Project: Musaidi iOS Voice Assistant — Transformation Roadmap Implementation

## Architecture
- **Host Application:** iOS 17+ SwiftUI (`Musaidi/`) using SwiftData local persistence, AVFoundation audio recording/playback, UserNotifications, and Network framework.
- **Core Package (`MusaidiCore`):** Zero-dependency pure Swift package (`Sources/MusaidiCore/`) providing domain business logic, two-phase save pipeline (`SavePipeline`), Arabic text search (`SearchMatcher`), prompt fencing, and Gemini API client.
- **Widgets:** `MusaidiAlarmWidget` Live Activity.
- **Build System:** Deterministic zero-dependency generator (`scripts/generate_project.py`).

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---------|-------------|-----------|--------|
| 1 | Dedicated Git Branch | Initialize git repo, commit baseline, checkout `feature/musaidi-roadmap-improvements` | M0 | User directive |
| 2 | RTL Directional Chevron (R-01) | Fix `chevron.backward` to `chevron.forward` in `ItemSummary` | M1 | PROJECT_REVIEW §4 |
| 3 | Reduce Motion Support (R-02) | Respect `accessibilityReduceMotion` in waveform and breathing animations | M1 | PROJECT_REVIEW §3/4 |
| 4 | Hero Thinking State (R-03) | Show in-place progress indicator on hero card while AI processes audio | M1 | PROJECT_REVIEW §3 |
| 5 | Persistent Offline Banner (R-18) | Prominent top banner on HomeView clarifying safe offline queueing | M1 | PROJECT_REVIEW §3 |
| 6 | Acoustic Earcons (R-21) | Complement haptics with subtle system earcons for hands-free/car use | M1 | PROJECT_REVIEW §3 |
| 7 | Bluetooth Mic Support (R-04) | Switch session category to `.playAndRecord` with `.allowBluetooth` | M2 | PROJECT_REVIEW §1 |
| 8 | Playback Interruption Handling (R-05) | Observe `interruptionNotification` and `routeChangeNotification` | M2 | PROJECT_REVIEW §1 |
| 9 | Background Task Identifier (R-07) | Protect in-flight AI requests with `UIBackgroundTaskIdentifier` | M2 | PROJECT_REVIEW §1 |
| 10 | AAC/M4A Audio Compression (R-14) | Transition recording to AAC/M4A (87.5% payload reduction) | M2 | PROJECT_REVIEW §1 |
| 11 | Structured Notes in Core (R-11) | Relocate `extractStructuredNotes` to `MusaidiCore` with 100% unit tests | M3 | PROJECT_REVIEW §2 |
| 12 | Decouple Models from Theme (R-12) | Remove `Theme.date` call from `Models.swift`, use Foundation formatting | M3 | PROJECT_REVIEW §2 |
| 13 | Test Target Harmonization (R-22) | Eliminate duplicate compilation of core tests in Xcode project generator | M3 | PROJECT_REVIEW §2 |
| 14 | SavedItem Audio Decoupling (R-06) | Add `audioFilename` directly to `SavedItem` to survive capture pruning | M4 | PROJECT_REVIEW §1/2 |
| 15 | Interactive Notifications & Auto-Pruning (R-15) | Clear delivered notifications, add Complete/Snooze banner actions | M4 | PROJECT_REVIEW §1 |
| 16 | Resilient Checklist Editing (R-16) | Preserve checklist states with `preservingChecks` in `acceptContentEdit` | M4 | PROJECT_REVIEW §1 |
| 17 | HomeView Decomposition (R-09) | Extract visualizer, chips, and highlights card into modular files | M5 | PROJECT_REVIEW §2 |
| 18 | View Deduplication (R-10) | Extract `ProjectFilterBar` and `CustomSnoozeSheet` reusable components | M5 | PROJECT_REVIEW §2/4 |
| 19 | Onboarding & Permission Priming (R-17) | First-launch onboarding sheet explaining voice capabilities & priming perms | M5 | PROJECT_REVIEW §3 |
| 20 | Full Verification & Release IPA (R-E2E) | Verify SPM suite, regenerate project, and compile release IPA | M6 | PROJECT_REVIEW §Verification |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M0 | Git Branch Setup | Git init/check, commit baseline, checkout `feature/musaidi-roadmap-improvements` | none | DONE (Commit `a438583`) |
| M1 | UI/UX & Sensory Wins | R-01 (Chevron), R-02 (ReduceMotion), R-03 (Hero Thinking), R-18 (Offline Banner), R-21 (Earcons) | M0 | DONE (Commit `c8865be`) |
| M2 | Audio, Playback & Lifecycle | R-04 (Bluetooth Mic), R-05 (Interruption), R-07 (Background Task), R-14 (AAC/M4A) | M0 | DONE (Commit `6e50bc4`, Audited CLEAN) |
| M3 | Core Domain & Packaging | R-11 (`extractStructuredNotes` in Core), R-12 (Decouple Theme), R-22 (Test Harmonization) | M0 | DONE (Commit `f20ecf5`) |
| M4 | Persistence & Data Resilience | R-06 (SavedItem Audio), R-15 (Interactive Notifications), R-16 (Checklist Reconciliation) | M2, M3 | DONE (Commit `6bfbff8`) |
| M5 | Presentation Modularity & Onboarding | R-09 (Decompose HomeView), R-10 (Deduplicate Views), R-17 (Onboarding Sheet) | M1, M3 | DONE (Commit `fb3ec5f`) |
| M6 | Regression Verification & Build | Full SPM tests, xcodebuild verification, release IPA check | M1-M5 | IN_PROGRESS |

## Interface Contracts

### Audio & Session Contract (M2 - Complete)
- `AudioRecorder`:
  - Category `.playAndRecord` with options `[.allowBluetooth, .defaultToSpeaker]`.
  - Recording settings: MPEG4AAC mono, 16 kHz, 32 kbps (`kAudioFormatMPEG4AAC`).
- `AudioPlaybackCoordinator` (`AudioFiles.swift`):
  - Observes `AVAudioSession.interruptionNotification` and `AVAudioSession.routeChangeNotification`.
  - Stops playback when interrupted or when current route becomes unavailable.
- `AppStore`:
  - Background task wrapping for queue processing via `BackgroundTaskManaging` / `UIApplication.shared.beginBackgroundTask(withName:expirationHandler:)`.

### Core Text Processing Contract (M3 - Complete)
- `MusaidiCore/StructuredNotesExtractor.swift`:
  - Pure Swift enum/struct `StructuredNotesExtractor` with `public static func extract(from transcript: String) -> [String]`.
  - Complete Arabic bullet and ordinal list parsing (`أولاً`, `ثانياً`, `1.`, `-`, `*`, `•`).
  - Zero UI or SwiftData dependency.
- `MusaidiDateFormatter.swift`:
  - Foundation DateFormatter using Arabic locale and Latin digits.
  - Decoupled `Models.swift` completely from `Theme.date`.
- `scripts/generate_project.py`:
  - Updated `test_sources` so `Tests/MusaidiCoreTests` is not compiled directly inside `MusaidiTests.xctest`.

### Persistence & Data Resilience Contract (M4 - Complete)
- `SavedItem`:
  - Holds `audioFilename: String?` directly.
  - Populated during `SavePipeline` finish/prepare.
  - Audio playback fallback: checks `item.audioFilename ?? capture.audioFilename`.
  - Dual-table deletion protection preserves shared audio recordings across split items.
- `NotificationService`:
  - Prunes delivered notifications before checking pending count.
  - Adds interactive actions (`Complete`, `Snooze 1h`).
- `AppStore.acceptContentEdit`:
  - Reconciles checklist state using `preservingChecks`.

### Presentation Modularity & Onboarding Contract (M5 - Next)
- `Musaidi/Views/Components/`:
  - `WaveformVisualizer.swift`: Audio waveform rendering respecting `accessibilityReduceMotion`.
  - `QuickPromptChipsView.swift`: Quick prompt chips and action selectors.
  - `TodayProductivityHighlightsCard.swift`: Productivity card and summary stats.
  - `ProjectFilterBar.swift`: Reusable Arabic project filter bar.
  - `CustomSnoozeSheet.swift`: Reusable custom snooze duration sheet.
- `Musaidi/Views/OnboardingView.swift`:
  - First-launch onboarding sheet explaining voice capabilities, privacy, and local storage.
  - Permission priming before native iOS prompts.
  - Triggered via `@AppStorage("hasCompletedOnboarding")`.

## Code Layout
- `Sources/MusaidiCore/`: Pure Swift domain logic (SPM)
  - `StructuredNotesExtractor.swift` [M3]
  - `MusaidiDateFormatter.swift` [M3]
  - `Proposal.swift`, `SavePipeline.swift`, `GeminiClient.swift`, `SearchMatcher.swift`, `MarkdownBlock.swift`
- `Tests/MusaidiCoreTests/`: Pure Swift test suites (SPM)
  - `StructuredNotesExtractorTests.swift` [M3]
  - `M4AdversarialStressTests.swift` [M4]
- `Musaidi/Models/`: SwiftData persistence models
  - `Models.swift`
- `Musaidi/Services/`: Application services
  - `AudioRecorder.swift`, `AudioFiles.swift`, `AppStore.swift`, `NotificationService.swift`, `Haptics.swift`
- `scripts/`:
  - `generate_project.py`, `test_core.sh`, `build_ipa.sh`
- `Musaidi/Views/Components/`: Modular presentation components [M5]
  - `WaveformVisualizer.swift`, `QuickPromptChipsView.swift`, `TodayProductivityHighlightsCard.swift`
  - `ProjectFilterBar.swift`, `CustomSnoozeSheet.swift`
- `Musaidi/Views/`:
  - `HomeView.swift`, `RootView.swift`, `OnboardingView.swift`, `RemindersView.swift`, `LibraryView.swift`, `ItemRow.swift`

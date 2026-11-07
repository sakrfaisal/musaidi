# Project: Musaidi (مساعدي) — UI/UX Modernization & New Features

## Architecture
- **Presentation Layer (`Musaidi/Views`):** SwiftUI (iOS 17+), declarative views, right-to-left layout direction, San Francisco Arabic typography with Latin numerals (`0-9`), reactive query binding with SwiftData `@Query`.
- **Coordinator & State Store (`Musaidi/Services/AppStore.swift`):** Single source of truth, `@MainActor @Observable final class AppStore`, managing offline capture queue, active recording, playback, network connectivity, and SwiftData transactional persistence.
- **Domain & Core Package (`Sources/MusaidiCore`):** Completely decoupled pure Swift package targeting iOS 17 and macOS 14. Implements models (`Proposal`, `ItemDraft`, `ItemKind`), strict JSON schema validation, two-phase commit protocol (`SavePipeline`, `ItemRepository`, `ReminderScheduling`), and resilient Google Gemini REST client (`GeminiClient`). Zero external dependencies.
- **Audio Pipeline (`Musaidi/Services/AudioRecorder.swift`, `AudioPlaybackCoordinator`):** Native `AVAudioRecorder` capturing 16kHz 16-bit mono Linear PCM WAV files; `AVAudioPlayer` for local audio playback; sandboxed storage in `Application Support/Recordings/`.
- **System Services:** `NotificationService` managing local notifications via `UNUserNotificationCenter` with a 60-reminder iOS limit; `Connectivity` monitoring network state via `NWPathMonitor`.

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---------|-------------|-----------|--------|
| 1 | Live Audio Metering | Enable `isMeteringEnabled = true` in `AudioRecorder` and publish real-time audio power levels (0.0 to 1.0) | M1 | Survey (Explorer 1 & 2) |
| 2 | Dynamic Waveform Visualizer | Animated, reactive waveform bars and pulsing aura inside the hero recording button responding to audio levels | M1 | Survey (Explorer 2 & 3) |
| 3 | Multisensory Haptics Engine | Tactile feedback for record start, stop, submission, completion, snooze, deletion, and 110s timeout warning | M1 | Survey (Explorer 2 & 3) |
| 4 | VoiceOver Live Announcements | Audible accessibility announcements via `AccessibilityNotification.Announcement` on recording start and save commit | M1 | Survey (Explorer 2) |
| 5 | Adaptive Action Color | Update `Theme.action` to dynamically adapt between light (rich teal `#146477`) and dark (vibrant cyan `#3DB2CD`) | M2 | Survey (Explorer 2) |
| 6 | Uniform Sheet & Form Styling | Match background, surface, and card styling in `ItemEditor` and `ProjectsView` to the core design system | M2 | Survey (Explorer 2) |
| 7 | Expanded Touch Targets | Guarantee minimum 44x44pt touch area for trash icons, settings rows, and list action buttons | M2 | Survey (Explorer 2) |
| 8 | AX Dynamic Type Flexibility | Ensure hero record button and summary icons scale gracefully under accessibility text sizes without clipping | M2 | Survey (Explorer 2) |
| 9 | Quick Snooze Presets Menu | Instant one-tap snooze options (+1 hour, tonight 8pm, tomorrow 9am, or custom date picker) in `ItemRow` | M3 | Survey (Explorer 2 & 3) |
| 10 | Native Swipe Actions | iOS standard `.swipeActions` on `RemindersView` and `LibraryView` lists (swipe right to complete, swipe left to delete/snooze) | M3 | Survey (Explorer 2 & 3) |
| 11 | Instant Search & Filter | `.searchable` modifier in `RemindersView` and `LibraryView` filtering by title, full transcript, and project | M3 | Survey (Explorer 2 & 3) |
| 12 | Dismiss Rejected Captures | One-tap dismiss/hide button for multi-item rejected captures in `PendingRow` | M3 | Survey (Explorer 2 & 3) |
| 13 | Saved Audio Playback & Speed Controls | In-line audio playback with speed controls (1x, 1.25x, 1.5x, 2x) for saved items retaining local audio files | M4 | Survey (Explorer 1 & 3) |
| 14 | Assistant Persona & Style Selector | Configurable AI response style (Concise/موجز, Balanced/متوازن, Detailed/مفصل) in `SettingsView` and Gemini prompt | M4 | Survey (Explorer 3) |
| 15 | Quick Voice Action Chips | Interactive suggestion chips above the text input on Home screen for quick common voice actions | M4 | Survey (Explorer 1 & 3) |
| 16 | Item Share & Markdown Export | Share sheet integration via `ShareLink` exporting items as formatted text or Markdown | M4 | Survey (Explorer 3) |
| 17 | Today's Productivity Highlights | Dynamic summary card on Home screen showing today's due reminders count and completed items | M4 | Survey (Explorer 3) |
| 18 | E2E Opaque-Box Test Suite | Comprehensive multi-tier test suite verifying all user-facing requirements independently | M5 / E2E Track | Survey (Explorer 3) |
| 19 | Adversarial Coverage Hardening | White-box stress tests, edge case injection, and regression guards | M5 | Survey (Explorer 3) |
| 20 | Headless Release IPA Build | Deterministic release build producing unsigned IPA ready for Sideloadly physical iPhone deployment | M5 | Survey (Explorer 3) |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M1 | Sensory Voice Experience & Audio Feedback | Audio metering, dynamic waveforms, haptics engine, VoiceOver announcements | none | DONE |
| M2 | Design System Polish & Universal Accessibility | Adaptive action color, uniform sheet forms, 44pt touch targets, Dynamic Type scaling | none | DONE |
| M3 | Fluid Interactions & Productivity Workflows | Quick snooze menu, swipe actions, instant search/filter, rejected capture dismissal | none | DONE |
| M4 | Smart New Features & Assistant Intelligence | Saved audio playback + speed, assistant persona settings, voice prompt chips, share/export, productivity card | M1, M2, M3 | DONE |
| M5 | Final Milestone: E2E Test Suite & IPA Release | 100% pass of E2E test suite (Tiers 1-4), Tier 5 adversarial hardening, verified headless IPA build | M1, M2, M3, M4, TEST_READY | DONE |

## Interface Contracts

### Audio Metering & Haptics Contract (M1)
- `AudioRecorder`:
  - Property: `var audioLevel: Float` (normalized 0.0 to 1.0, published on `@MainActor`)
  - Method: `isMeteringEnabled = true` configured on `AVAudioRecorder`
  - Timer: 30Hz light polling loop while `isRecording == true` calling `recorder.updateMeters()` and calculating normalized linear level.
- `Haptics`:
  - Static enum/struct `Haptics` in `Musaidi/Services/Haptics.swift`:
    - `playRecordStart()`: `UIImpactFeedbackGenerator(style: .medium)`
    - `playRecordStop()`: `UIImpactFeedbackGenerator(style: .light)`
    - `playSuccess()`: `UINotificationFeedbackGenerator().notificationOccurred(.success)`
    - `playWarning()`: `UINotificationFeedbackGenerator().notificationOccurred(.warning)`
    - `playSelection()`: `UISelectionFeedbackGenerator().selectionChanged()`

### Design System Contract (M2)
- `Theme.swift`:
  - `Theme.action`: `Color.adaptive(light: Color(red: 0.08, green: 0.39, blue: 0.47), dark: Color(red: 0.24, green: 0.70, blue: 0.80))`
  - Helper modifier: `.musaidiTouchTarget()` guaranteeing minimum 44x44pt interactive bounds.
  - Sheet styling: `.musaidiSheetStyle()` providing consistent background and navigation styling for modal forms.

### List Interactions & Snooze Contract (M3)
- `ItemRow`:
  - Quick Snooze callback / action:
    - Snooze +1 hour: `store.updateDue(item: item, newDue: Date().addingTimeInterval(3600))`
    - Snooze Tonight 8pm: `store.updateDue(item: item, newDue: next8PM(from: Date()))`
    - Snooze Tomorrow 9am: `store.updateDue(item: item, newDue: next9AM(from: Date()))`
    - Custom: opens sheet `DatePicker`
- `RemindersView` & `LibraryView`:
  - `.searchable(text: $searchText, prompt: "ابحث...")`
  - `.swipeActions(edge: .leading) { Button("إتمام") { store.complete(item: item) } }`
  - `.swipeActions(edge: .trailing) { Button("حذف", role: .destructive) { ... } }`

### Assistant Persona & Playback Contract (M4)
- `AssistantPersona`:
  - Enum `AssistantPersona: String, CaseIterable, Codable`: `.concise` ("موجز"), `.balanced` ("متوازن"), `.detailed` ("مفصل")
  - Persisted via `@AppStorage("assistantPersona")`
  - Injected into `GeminiClient` / system prompt: adds explicit style instruction ("اجعل صياغة العنوان والتفاصيل موجزة ومباشرة" / "متوازنة" / "مفصلة").
- Saved Audio Playback:
  - `AudioPlaybackCoordinator`:
    - Add rate control: `player.enableRate = true; player.rate = selectedRate`
    - Expose `playbackRate: Float` (1.0, 1.25, 1.5, 2.0).
- Share / Export:
  - Formatted text / Markdown generation from `SavedItem` with `ShareLink`.

## Code Layout
- `Musaidi/Services/AudioRecorder.swift` — Owned by M1
- `Musaidi/Services/Haptics.swift` — Owned by M1
- `Musaidi/Views/HomeView.swift` — Owned by M1, M4
- `Musaidi/Views/Theme.swift` — Owned by M2
- `Musaidi/Views/SettingsView.swift` — Owned by M2, M4
- `Musaidi/Views/ItemEditor.swift` — Owned by M2
- `Musaidi/Views/ProjectsView.swift` — Owned by M2
- `Musaidi/Views/ItemRow.swift` — Owned by M3, M4
- `Musaidi/Views/RemindersView.swift` — Owned by M3
- `Musaidi/Views/LibraryView.swift` — Owned by M3
- `Musaidi/Views/PendingRow.swift` — Owned by M3, M4
- `Musaidi/Services/AppStore.swift` — Owned by M4
- `Sources/MusaidiCore/GeminiClient.swift` — Owned by M4
- `Tests/` & `MusaidiTests/` — Owned by E2E Track & M5
- `scripts/build_ipa.sh` — Owned by M5

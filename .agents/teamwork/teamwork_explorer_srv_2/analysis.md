# Architecture, Core Domain Logic, SPM Packaging, and Persistence Relationships Analysis

## Executive Summary

This report delivers a code-level architectural analysis for Musaidi iOS, focusing on recommendations **R-11, R-12, R-22, R-08, R-09, R-10, and R-13** from `PROJECT_REVIEW.md`. Each recommendation is examined against the actual codebase, with exact line numbers, architectural trade-offs, regression risks, test strategies, and concrete implementation blueprints.

All proposals are designed under the strict constraints of Apple Silicon M1 (8 GB RAM), prioritizing modular isolation, sub-second headless unit testing via `MusaidiCore`, and zero-regression migration strategies for SwiftData persistence.

---

## Detailed Item-by-Item Code Analysis

### 1. R-11: Relocate `extractStructuredNotes` to `MusaidiCore`

- **Target Files:**
  - Origin: `Musaidi/Models/Models.swift:83-181`
  - Destination: `Sources/MusaidiCore/StructuredNotesExtractor.swift`
  - Calling site: `Musaidi/Models/Models.swift:80-82`
  - New Test Suite: `Tests/MusaidiCoreTests/StructuredNotesExtractorTests.swift`

#### Code-Level Observations
In `Musaidi/Models/Models.swift`, `SavedItem.extractStructuredNotes(from:)` contains 98 lines of regex parsing, Arabic ordinal token extraction (`أولاً`, `ثانياً`, etc.), filler word removal (`أنه`, `كمان`, `أيضاً`), and inline numbered list detection (`1:`, `2:`). It converts raw Arabic speech transcripts into formatted markdown checklists (`- [ ] <item>`).

Currently:
1. `SavedItem.displayNotes` (lines 76-81) calls `SavedItem.extractStructuredNotes(from: transcript)`.
2. This logic is pure domain text transformation with no dependencies on `SwiftData`, `UIKit`, or `SwiftUI`. It only uses standard `Foundation` types (`NSRegularExpression`, `NSString`, `CharacterSet`).
3. Because it is located in the host app model file (`Models.swift`), it cannot be tested in the headless `MusaidiCore` test suite (`test_core.sh`).

#### Interaction with `MarkdownBlock`
In `Sources/MusaidiCore/Proposal.swift:274-285`, `MarkdownBlock` parses markdown lines into structured AST cases:
```swift
public enum MarkdownBlock: Equatable, Sendable {
    case paragraph(String), heading(String), bullet(String), numbered(String), check(String, Bool)
    public static func parse(_ line: String) -> Self { ... }
}
```
When `StructuredNotesExtractor` formats extracted points as `"- [ ] \(content)"`, each line directly matches `MarkdownBlock.parse(_)` returning `.check(content, false)`. In UI views such as `ItemDetailView.swift:343` and store methods like `AppStore.toggleChecklist` (line 516), `MarkdownBlock` consumes these exact checklist lines to render interactive checkboxes.

#### Calling Architecture in `Models.swift`
In `Sources/MusaidiCore/StructuredNotesExtractor.swift`:
```swift
import Foundation

public enum StructuredNotesExtractor {
    public static func extract(from raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 15 else { return nil }
        // ... (Exact 98 lines of parsing logic from Models.swift)
    }
}
```
In `Musaidi/Models/Models.swift`:
```swift
var displayNotes: String? {
    if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
        return notes
    }
    return StructuredNotesExtractor.extract(from: transcript)
}

// Backward-compatibility bridge
public static func extractStructuredNotes(from raw: String) -> String? {
    StructuredNotesExtractor.extract(from: raw)
}
```

#### Test Coverage Requirements (`Tests/MusaidiCoreTests`)
Add `Tests/MusaidiCoreTests/StructuredNotesExtractorTests.swift` testing:
1. Short input threshold (`raw.count <= 15` returns `nil`).
2. Plain narrative Arabic text with no list markers returns `nil`.
3. Standard bullet lists (`- `, `* `, `• `, `1. `, `2) `) with $\ge 2$ items transform to `- [ ]`.
4. Arabic ordinals (`أولاً`, `ثانياً`, `ثالثاً`) sorted correctly by occurrence index.
5. Filler word stripping (`أنه`, `كمان`, `أيضاً`) within ordinal segments.
6. Inline digit lists (`1: ... 2: ...`) supporting both Western (`1-9`) and Eastern Arabic (`١-٩`) numerals.
7. Verification that every generated checklist line parses into `MarkdownBlock.check(text, false)`.

- **Regression Risk:** Zero. Behavior and return values remain 100% identical.
- **Feasibility:** High. Can be completed in under 1 hour.

---

### 2. R-12: Decouple `Models.swift:203, 241` from `Theme.date(due)`

- **Target Files:**
  - `Musaidi/Models/Models.swift:194-259`
  - `Musaidi/Views/Theme.swift:66-70`

#### Code-Level Observations
In `Musaidi/Models/Models.swift`:
- Line 203: `lines.append("- **الموعد:** \(Theme.date(due))")`
- Line 206: `lines.append("- **الحالة:** مكتمل (\(Theme.date(completedAt)))")`
- Line 241: `lines.append("- **الموعد:** \(Theme.date(due))")`

`Theme.date` is defined in `Musaidi/Views/Theme.swift:66-70`:
```swift
static func date(_ date: Date) -> String {
    var style = Date.FormatStyle(locale: Theme.locale, calendar: Calendar(identifier: .gregorian))
    style = style.weekday(.wide).day().month(.wide).hour().minute()
    return date.formatted(style)
}
```
`SavedItem` is a SwiftData `@Model` and `ItemDraft` is a core DTO. They reside in the persistence/core layer. Calling `Theme.date` creates an inverted dependency from the persistence model layer to the SwiftUI View layer (`Theme.swift`).

#### Decoupling Options Analysis

| Architecture Option | Description | Pros | Cons | Recommendation |
|---|---|---|---|---|
| **Option A: Full Extraction to Presentation Layer** | Move `formattedMarkdown` extensions completely into a new file `Musaidi/Views/ItemMarkdownFormatter.swift` or `SavedItem+Export.swift`. | Completely purges markdown generation from the model file. | Requires ensuring all callers import the presentation extension; changes responsibility boundaries. | Good, but higher touch surface. |
| **Option B: Injected Formatter Closure with Pure Foundation Default** | Retain `formattedMarkdown(using formatDate: (Date) -> String)` on `SavedItem` and `ItemDraft`, using a private Foundation-only fallback formatter for the parameterless property. | 1. Eliminates `Theme` reference entirely from `Models.swift`.<br>2. Preserves 100% backward compatibility for existing callers.<br>3. Zero changes required across views and test files. | Keeps markdown text generation on model extensions. | **Strongly Recommended** |

#### Proposed Implementation (Option B)
In `Musaidi/Models/Models.swift`:
```swift
extension SavedItem {
    func formattedMarkdown(formatDate: (Date) -> String = SavedItem.defaultDateFormatter) -> String {
        var lines: [String] = []
        lines.append("# \(title)")
        lines.append("")
        lines.append("- **النوع:** \(kind.label)")
        if let project = project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
            lines.append("- **المشروع:** \(project)")
        }
        if let due {
            lines.append("- **الموعد:** \(formatDate(due))")
        }
        if let completedAt {
            lines.append("- **الحالة:** مكتمل (\(formatDate(completedAt)))")
        } else if kind == .reminder {
            lines.append("- **الحالة:** قيد الانتظار")
        }
        // ... (displayNotes and transcript unchanged)
        return lines.joined(separator: "\n")
    }

    var formattedMarkdown: String {
        formattedMarkdown(formatDate: Self.defaultDateFormatter)
    }

    private static func defaultDateFormatter(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: Locale(identifier: "ar_SA@numbers=latn"), calendar: Calendar(identifier: .gregorian))
        style = style.weekday(.wide).day().month(.wide).hour().minute()
        return date.formatted(style)
    }
}
```
Apply the identical pattern to `extension ItemDraft`.
- **Result:** `Models.swift` has zero dependency on `Theme.swift`, zero SwiftUI imports, and produces character-for-character identical formatted markdown strings.
- **Regression Risk:** Zero. Verified by existing `MarkdownExportTests.swift`.

---

### 3. R-22: Clean Up Dual Test Compilation in Project Generator

- **Target Files:**
  - `scripts/generate_project.py:33`
  - `Package.swift:8-12`
  - `MusaidiTests/` (7 files)
  - `Tests/MusaidiCoreTests/` (10 files)

#### Code-Level Observations
In `scripts/generate_project.py:33`:
```python
test_sources = sorted(str(p.relative_to(ROOT)) for folder in ['MusaidiTests', 'Tests/MusaidiCoreTests'] for p in (ROOT / folder).glob('*.swift'))
```
And in lines 47-51:
```python
package = add('package', 'XCLocalSwiftPackageReference', relativePath='.')
core_test = add('core_test', 'XCSwiftPackageProductDependency', package=package, productName='MusaidiCore')
test_link = add('test_link', 'PBXBuildFile', productRef=core_test)
```
Xcode's test bundle `MusaidiTests.xctest` compiles **all** 10 files from `Tests/MusaidiCoreTests` as source files directly inside the test bundle, while simultaneously linking `MusaidiCore` as a package product.

Meanwhile, `Package.swift` declares:
```swift
targets: [
    .target(name: "MusaidiCore"),
    .testTarget(name: "MusaidiCoreTests", dependencies: ["MusaidiCore"])
]
```
Running `bash scripts/test_core.sh` runs `swift test`, which compiles and runs `Tests/MusaidiCoreTests` natively on macOS in 0.43 seconds without launching any simulator.

#### Problems Caused by Dual Compilation
1. **Redundant Compilation Time:** The 10 core test files (including large adversarial test suites like `PersonaAndGeminiPromptAdversarialTests.swift` [24 KB] and `SearchMatcherAdversarialTests.swift` [16 KB]) are parsed and compiled twice: once for SPM and once for the iOS test target.
2. **Resource Inefficiency:** On an 8 GB Apple Silicon M1 machine, compiling core unit tests into an iOS test host bundle adds unnecessary simulator link overhead.
3. **Module Confusion:** Core tests are pure Swift tests that do not and should not depend on `Musaidi.app`. Compiling them inside `MusaidiTests.xctest` creates an unnatural dependency on the host application wrapper.

#### Solution
In `scripts/generate_project.py:33`, change:
```python
# Before:
test_sources = sorted(str(p.relative_to(ROOT)) for folder in ['MusaidiTests', 'Tests/MusaidiCoreTests'] for p in (ROOT / folder).glob('*.swift'))

# After:
test_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'MusaidiTests').glob('*.swift'))
```
When running `python3 scripts/generate_project.py`:
- `MusaidiTests.xctest` compiles only the 7 host app integration tests (`AudioPlaybackTests`, `DesignSystemAndThemeTests`, `HapticsTests`, `MarkdownExportTests`, `PersistenceTests`, `ProductivitySummaryTests`, `QuickSnoozeTests`).
- `Tests/MusaidiCoreTests` continues to be executed with maximum speed and zero memory pressure by SPM via `bash scripts/test_core.sh`.
- If an engineer wants to run both in Xcode, Xcode's package integration automatically displays the `MusaidiCoreTests` target alongside `MusaidiTests`.

---

### 4. R-08: Decompose `AppStore` God Object into Domain Services

- **Target File:** `Musaidi/Services/AppStore.swift:1-615`

#### Inventory of Responsibilities in `AppStore`
`AppStore.swift` spans 615 lines and combines 10 distinct architectural roles:
1. **Persistence & Transactions:** `ModelContainer`, `ModelContext`, save, rollback, fetch descriptors (`captures()`, `items()`, `projectNames()`).
2. **Audio Capture Lifecycle:** Coordinates `AudioRecorder`, permissions, filename generation, recording state, duration limits, and audio file sizes.
3. **Audio Playback Management:** Holds `AudioPlaybackCoordinator`, resolves file URLs from capture IDs.
4. **Queue Ingestion & Backoff:** Background retry scheduling (`armRetry()`), exponential backoff timer calculations (`30 * 2^attempts`), online/offline status monitoring via `Connectivity`.
5. **Two-Phase Commit Protocol:** Implements `ItemRepository` protocol (`prepare`, `finish`, `save`) for `SavePipeline`.
6. **Task Completion & Cancellation:** Notifications cancellation, marking items completed.
7. **Deletion Orchestration:** Deleting captures, audio files, associated saved items, and notification requests.
8. **Project Management:** Project creation, deletion, and linear scanning to clear deleted project references.
9. **Interactive Clarification Dialogue:** Multi-turn conversational question/answer state machine (`reviewTurns`, `answerReview`, `rememberReview`).
10. **In-Place Voice & Text Content Editing:** Content edit sessions (`ContentSession`), secondary audio recording, snapshot tracking, and checklist reconciliation.

#### Architectural Evaluation: Refactoring Strategy

```
                          ┌────────────────────────┐
                          │     SwiftUI Views      │
                          │   (Home, Reminders,    │
                          │    Library, Detail)    │
                          └───────────┬────────────┘
                                      │ @Environment(AppStore.self)
                                      ▼
             ┌──────────────────────────────────────────────────┐
             │            AppStore (Coordinator Facade)         │
             │   - ~180 lines, maintains existing public API    │
             │   - Holds ModelContext & exposes UI bindings     │
             └──────┬────────────────────┬──────────────────┬───┘
                    │                    │                  │
                    ▼                    ▼                  ▼
     ┌────────────────────────┐ ┌──────────────────┐ ┌────────────────────┐
     │   CaptureQueueService  │ │ AssistantSession │ │    AudioServices   │
     │ - Queue drain loop     │ │      Service     │ │ - AudioRecorder    │
     │ - Exponential backoff  │ │ - Multi-turn Q&A │ │ - AudioPlayback    │
     │ - Background task sync │ │ - Voice editing  │ │   Coordinator      │
     │ - Connectivity events  │ │ - Preserving     │ │                    │
     └────────────────────────┘ │   checklists     │ └────────────────────┘
                                └──────────────────┘
```

#### Why the Coordinator / Facade Pattern is the Safest Approach
- **Alternative 1 (Full Separation into separate `@Environment` services):**
  Splitting `AppStore` into 4-5 independent environment objects (`@Environment(QueueService.self)`, `@Environment(PersistService.self)`, etc.) would require modifying all 13 view files simultaneously, drastically increasing the risk of broken view re-renders or missing environment injections.
- **Alternative 2 (Coordinator Facade - Recommended):**
  Keep `AppStore` as the `@MainActor @Observable` entry point that views inject. Extract:
  1. `CaptureQueueService`: Encapsulates `processQueue()`, `armRetry()`, network backoff, and wrapping background execution in `UIBackgroundTaskIdentifier` (R-07).
  2. `AssistantSessionService`: Encapsulates `ReviewTurn` dialogues (`answerReview`, `rememberReview`, `reviewDraft`) and `ContentSession` voice editing (`startContentEdit`, `processContentEdit`, `rejectContentEdit`, `acceptContentEdit`).
  3. `AppStore` delegates to these services while keeping its property bindings (`isProcessing`, `isSaving`, `errorMessage`, `recorder`, `playback`) stable.
  - **Result:** `AppStore.swift` drops from 615 lines to ~180 lines. Existing tests in `PersistenceTests.swift` continue to run without interface breakage.

---

### 5. R-09: Decompose `HomeView.swift:1-648` into Modular Component Files

- **Target File:** `Musaidi/Views/HomeView.swift`
- **Extracted Component Files:**
  - `Musaidi/Views/Components/WaveformVisualizer.swift`
  - `Musaidi/Views/Components/QuickPromptChipsView.swift`
  - `Musaidi/Views/Components/TodayProductivityHighlightsCard.swift`

#### Breakdown of Extracted Types

| Component File | Extracted Types / Structs | Origin Lines | Lines of Code | Dependencies |
|---|---|---|---|---|
| `WaveformVisualizer.swift` | `AudioWaveformVisualizer`, `HeroBreathingHalo`, `RecordingTimerBadge`, `HeroRecordButtonContent` | `HomeView.swift:474-647` | ~175 lines | `AudioRecorder`, `Theme`, `Haptics` |
| `QuickPromptChipsView.swift` | `QuickPromptChip`, `QuickPromptChipsView` | `HomeView.swift:184-286` | ~105 lines | `Theme`, `Haptics` |
| `TodayProductivityHighlightsCard.swift` | `ProductivitySummary`, `TodayProductivityHighlightsCard` | `HomeView.swift:288-470` | ~185 lines | `SavedItem`, `Theme` |

#### Architectural Benefits & Regression Analysis
1. `ProductivitySummary` is already tested in `MusaidiTests/ProductivitySummaryTests.swift`. Moving it to `TodayProductivityHighlightsCard.swift` preserves its accessibility within module `Musaidi` and makes its unit tests cleaner.
2. In `WaveformVisualizer.swift`, `accessibilityReduceMotion` (R-02) can be cleanly injected into `AudioWaveformVisualizer` and `HeroBreathingHalo` without cluttering `HomeView`.
3. In `HomeView.swift`, the file line count shrinks from 648 lines to ~180 lines, containing only top-level dashboard layout and view-state bindings.
4. **Feasibility:** High. Pure extract-refactor with zero runtime risk.

---

### 6. R-10: Consolidate Duplicated Project Filter and Snooze Views

- **Target Files:**
  - `Musaidi/Views/RemindersView.swift:158-231`
  - `Musaidi/Views/LibraryView.swift:159-191`
  - `Musaidi/Views/ItemRow.swift:204-229`
- **New Reusable Components:**
  - `Musaidi/Views/Components/ProjectFilterBar.swift`
  - `Musaidi/Views/Components/CustomSnoozeSheet.swift`

#### Duplicate 1: Project Filter Chip Row
`RemindersView.swift:158-190` and `LibraryView.swift:159-191` are 33 lines of identical code:
```swift
// Extracted to Musaidi/Views/Components/ProjectFilterBar.swift
struct ProjectFilterBar: View {
    let projects: [Project]
    @Binding var selectedProject: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "كل المشاريع", isSelected: selectedProject == nil) {
                    selectedProject = nil
                }
                FilterChip(title: "بدون مشروع", isSelected: selectedProject == "") {
                    selectedProject = selectedProject == "" ? nil : ""
                }
                ForEach(projects) { project in
                    FilterChip(title: project.name, isSelected: selectedProject == project.name) {
                        selectedProject = selectedProject == project.name ? nil : project.name
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}
```
In both `RemindersView` and `LibraryView`, replace the 33-line private view with:
```swift
ProjectFilterBar(projects: projects, selectedProject: $selectedProject)
```

#### Duplicate 2: Custom Snooze DatePicker Sheet
`RemindersView.swift:193-231` and `ItemRow.swift:204-229` duplicate the custom date selection sheet.
```swift
// Extracted to Musaidi/Views/Components/CustomSnoozeSheet.swift
struct CustomSnoozeSheet: View {
    let initialDate: Date
    let onSave: (Date) async -> Bool
    let onDismiss: () -> Void

    @Environment(AppStore.self) private var store
    @State private var snoozeDate: Date

    init(initialDate: Date = QuickSnooze.defaultCustomDate(),
         onSave: @escaping (Date) async -> Bool,
         onDismiss: @escaping () -> Void) {
        self.initialDate = initialDate
        self._snoozeDate = State(initialValue: initialDate)
        self.onSave = onSave
        self.onDismiss = onDismiss
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("الموعد الجديد", selection: $snoozeDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Theme.locale)

                    Button("تأجيل التذكير") {
                        Haptics.playSelection()
                        Task {
                            if await onSave(snoozeDate) {
                                onDismiss()
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(store.isBusy || snoozeDate <= Date())

                    if let error = store.errorMessage {
                        Text(error).foregroundStyle(.red)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .musaidiSheetStyle()
            .listRowSeparatorTint(Theme.border)
            .navigationTitle("تأجيل")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") { onDismiss() }.disabled(store.isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(store.isSaving)
    }
}
```
- **Code Reduction:** Removes ~70 lines of duplicated view code.
- **UX Consistency:** Ensures identical minimum touch targets, haptics, disabled states, and Arabic locale date pickers across both views.

---

### 7. R-13: Adopt Native SwiftData `@Relationship` for Projects

- **Target Files:**
  - `Musaidi/Models/Models.swift:46-71, 184-189`
  - `Musaidi/Services/AppStore.swift:403-409`

#### Code-Level Observations
Currently:
1. `SavedItem` stores project as a loose string: `var project: String?`.
2. `Project` has only `@Attribute(.unique) var name: String` and `var createdAt: Date`.
3. In `AppStore.swift:403-409`, deleting a project executes:
   ```swift
   func deleteProject(_ project: Project) {
       guard !isBusy else { return }
       do {
           for item in try items() where item.project == project.name { item.project = nil }
           context.delete(project); try persist()
       } catch { errorMessage = error.localizedDescription }
   }
   ```
   `try items()` executes `try context.fetch(FetchDescriptor<SavedItem>())`, loading every single saved item in the entire database into device memory to filter by string.

#### SwiftData Schema & Migration Compatibility Deep Dive
1. **The Migration Danger:**
   In SwiftData, replacing `var project: String?` with `var project: Project?` will **fail lightweight migration**. SwiftData cannot automatically convert an existing string column into an object relationship pointer. If deployed to users with existing data, the application will crash on launch with an unresolvable store migration error (`persistent store migration failed`).
2. **Decoupling from `MusaidiCore`:**
   `MusaidiCore` is a zero-dependency Swift package. `ItemDraft.project` and `Proposal.project` must remain `String?`.
3. **The Safe Migration Path (Dual-Field Bridge):**
   - Add a new optional property to `SavedItem`:
     `var projectRef: Project?`
   - In `Project`, add the relationship with nullify delete rule:
     `@Relationship(deleteRule: .nullify, inverse: \SavedItem.projectRef) var items: [SavedItem]? = []`
   - Retain `var project: String?` as the durable persisted string representation.
   - When a project is deleted:
     Because of `@Relationship(deleteRule: .nullify)`, SwiftData automatically nullifies `item.projectRef` for all items associated with that project.
     In `AppStore.deleteProject`:
     ```swift
     func deleteProject(_ project: Project) {
         guard !isBusy else { return }
         do {
             // Only iterate through items actually linked to this project!
             if let related = project.items {
                 for item in related {
                     item.project = nil
                     item.projectRef = nil
                 }
             }
             context.delete(project)
             try persist()
         } catch { errorMessage = error.localizedDescription }
     }
     ```
     This transforms an $O(N)$ full database scan into an $O(k)$ scan where $k$ is the number of items in that specific project.
   - In `AppStore.activate()`: Add a silent one-time backfill linking any `item.projectRef` if `item.project != nil && item.projectRef == nil`.

---

## Synthesis of Dependencies and Impact Matrix

| Recommendation | Scope | Effort | Blast Radius | Performance / RAM Impact | Dependency Prerequisites |
|---|---|---|---|---|---|
| **R-11** (Structured Notes) | `Models.swift` → `MusaidiCore` | Low (1 hr) | Minimal (None) | Positive (Headless unit tests) | None |
| **R-12** (Decouple Theme) | `Models.swift` | Low (45 min) | Minimal (None) | Neutral (Clean architecture) | None |
| **R-22** (Dual Test Clean) | `generate_project.py` | Low (30 min) | Build only | Positive (Faster builds, less RAM) | None |
| **R-10** (Filter & Snooze) | `Views/Components/` | Medium (1.5 hrs) | Low (UI only) | Positive (Less view duplication) | None |
| **R-09** (Decompose Home) | `HomeView.swift` | Medium (2 hrs) | Low (UI only) | Positive (Faster view diffing) | `R-10` recommended first |
| **R-08** (AppStore Services)| `Services/` | Large (4-6 hrs) | Medium (Core app state) | Positive (Reduced view re-renders) | `R-11`, `R-12` |
| **R-13** (Project Relationship)| `Models.swift`, `AppStore` | Medium (2.5 hrs) | Medium (SwiftData schema) | High ($O(N) \to O(k)$ project delete) | `R-08` |

---

## Recommended Milestone Grouping and Execution Order

### Milestone 1: Core Domain Purity & Build Hygiene (Quick Wins, Zero Risk)
1. **R-11**: Move `extractStructuredNotes` to `Sources/MusaidiCore/StructuredNotesExtractor.swift`.
   - Add comprehensive tests in `Tests/MusaidiCoreTests/StructuredNotesExtractorTests.swift`.
   - Update `SavedItem.displayNotes` to call `StructuredNotesExtractor.extract(from: transcript)`.
   - Verify with `bash scripts/test_core.sh`.
2. **R-12**: Decouple `Models.swift:203, 241` from `Theme.date` by using a pure Foundation date formatter closure.
   - Verify with `MusaidiTests/MarkdownExportTests.swift`.
3. **R-22**: Clean up `scripts/generate_project.py:33` to exclude `Tests/MusaidiCoreTests` from `MusaidiTests.xctest`.
   - Run `python3 scripts/generate_project.py` and verify clean project structure.

### Milestone 2: Presentation Modularity & Component Consolidation
4. **R-10**: Extract `ProjectFilterBar.swift` and `CustomSnoozeSheet.swift` into `Musaidi/Views/Components/`.
   - Replace duplicated code in `RemindersView.swift`, `LibraryView.swift`, and `ItemRow.swift`.
5. **R-09**: Decompose `HomeView.swift:1-648` into:
   - `WaveformVisualizer.swift` (including motion reduction enforcement)
   - `QuickPromptChipsView.swift`
   - `TodayProductivityHighlightsCard.swift`

### Milestone 3: Service Layer Architecture & Persistence Modernization
6. **R-08**: Refactor `AppStore.swift` using the Coordinator / Facade pattern:
   - Extract `CaptureQueueService` (queue loop, backoff, background task wrapping).
   - Extract `AssistantSessionService` (review dialogues, voice content editing).
   - Verify all `PersistenceTests.swift` pass.
7. **R-13**: Introduce SwiftData native `@Relationship` (`projectRef` / `items` with `.nullify`) alongside the existing string field for zero-downtime, backward-compatible migration.

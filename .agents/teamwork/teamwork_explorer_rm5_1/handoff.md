# Handoff Report: Investigation of R-09 (Decompose HomeView.swift)

**Agent**: `teamwork_explorer_rm5_1` (Read-Only Explorer)  
**Date**: 2026-11-08  
**Target Milestone**: RM-5 (Presentation Modularity & Onboarding)  
**Objective**: Architectural analysis and extraction plan for R-09: Decompose `Musaidi/Views/HomeView.swift` into modular component files under `Musaidi/Views/Components/`.

---

## 1. Observation

### 1.1 Current Structure of `Musaidi/Views/HomeView.swift`
Direct inspection of `Musaidi/Views/HomeView.swift` (723 lines) revealed 11 distinct types, nested structs, and subviews:

1. **`HomeView`** (lines 5–198): Main screen container, orchestrating the `ScrollView`, queries, states, safe area insets, and sheets.
2. **`HomeView.ResultTarget`** (lines 6–9): Local helper struct for undo/edit sheet targets (`id: UUID`, `draft: ItemDraft`).
3. **`QuickPromptChip`** (lines 202–232): Model struct (`Identifiable, Sendable`) with static presets (`allChips`).
4. **`QuickPromptChipsView`** (lines 234–310): Horizontal scrollable chip picker with prefix manipulation and haptic feedback.
5. **`ProductivitySummary`** (lines 314–357): Pure data computation struct calculating due, completed, overdue counts, and next upcoming reminder.
6. **`TodayProductivityHighlightsCard`** (lines 359–494): UI card displaying today's productivity metrics and upcoming reminder glance.
7. **`OfflineStatusBanner`** (lines 498–525): Sticky offline warning banner (added in M1 / R-18).
8. **`RecordingTimerBadge`** (lines 529–536): Private helper subview displaying recording time elapsed vs 120s.
9. **`HeroRecordButtonContent`** (lines 538–586): Private helper subview rendering the internal content of the large record button.
10. **`AudioWaveformVisualizer`** (lines 590–670): 7-bar animated audio visualizer with bell-curve multipliers, dynamic power curve, and `accessibilityReduceMotion` checks.
11. **`HeroBreathingHalo`** (lines 674–722): Dual-layer radial blur halo with breathing animation and `accessibilityReduceMotion` checks.

### 1.2 Existing Tests Dependency
Inspection of `MusaidiTests/ProductivitySummaryTests.swift` (78 lines) showed that unit tests directly instantiate `ProductivitySummary` via `@testable import Musaidi`:
```swift
4: @testable import Musaidi
...
9: let summary = ProductivitySummary(items: [])
...
52: let summary = ProductivitySummary(items: items, now: now, calendar: calendar)
...
74: let summary = ProductivitySummary(items: [itemLater, itemSooner], now: now, calendar: calendar)
```
Its initializer signature: `init(items: [SavedItem], now: Date = Date(), calendar: Calendar = .current)` and its property names (`dueCount`, `completedCount`, `overdueCount`, `nextReminder`) are contractual public/internal API for tests.

### 1.3 `scripts/generate_project.py` Project Generation Logic
Lines 29–38 of `scripts/generate_project.py`:
```python
29: app_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'Musaidi').rglob('*.swift'))
30: shared_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'MusaidiAlarmShared').glob('*.swift'))
31: widget_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'MusaidiAlarmWidget').glob('*.swift'))
32: app_sources += shared_sources
33: test_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'MusaidiTests').glob('*.swift'))
34: app_files = [file(p, 'sourcecode.swift') for p in app_sources]
```
`rglob('*.swift')` automatically discovers any Swift file placed under `Musaidi/Views/Components/` (or any subfolder of `Musaidi/`). However, Xcode and `xcodebuild` rely on the generated `Musaidi.xcodeproj/project.pbxproj`. New files will not be known to Xcode until `python3 scripts/generate_project.py` is re-run.

### 1.4 Baseline Build & Test Execution
- Executing `bash scripts/test_core.sh` runs 186 unit tests across 20 suites in `0.443s`: **All 186 tests passed**.
- Executing `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Musaidi.xcodeproj -scheme Musaidi -destination 'generic/platform=iOS' -jobs 1 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build` succeeded in 24 seconds with **0 errors**.

---

## 2. Logic Chain

1. **Anti-pattern Resolution (A-W4)**:
   - `HomeView.swift` is currently 723 lines long and violates separation of concerns by mixing low-level math/animation rendering (`AudioWaveformVisualizer`, `HeroBreathingHalo`), complex calendar date arithmetic (`ProductivitySummary`), horizontal chip selection logic (`QuickPromptChipsView`), and screen layout orchestration.
   - Extracting the 3 distinct sub-domains into `Musaidi/Views/Components/` removes ~430 lines from `HomeView.swift`, reducing it to ~293 lines (~60% reduction).

2. **Component Boundary Isolation**:
   - **`WaveformVisualizer.swift`**:
     - Contains `AudioWaveformVisualizer` and `HeroBreathingHalo`.
     - Both interact with `AudioRecorder` (observing `recorder.audioLevel` and `recorder.isRecording`) or accept explicit test levels (`explicitLevel: Float`).
     - Both observe `@Environment(\.accessibilityReduceMotion) private var reduceMotion` to disable continuous animations (satisfying R-02 and UX-W2/UI-W2).
     - Co-locating them in `WaveformVisualizer.swift` groups the entire audio visualization layer together.
   - **`QuickPromptChipsView.swift`**:
     - Contains `QuickPromptChip` and `QuickPromptChipsView`.
     - Interacts with `@Binding var text: String`, `@FocusState.Binding var isFocused: Bool`, and flags `isRecording: Bool`, `canAccept: Bool`.
     - Encapsulates prefix manipulation logic (replacing prefix if empty/matching another chip, or swapping prefixes while preserving user input text).
     - Triggers `Haptics.playSelection()`.
   - **`TodayProductivityHighlightsCard.swift`**:
     - Contains `ProductivitySummary` and `TodayProductivityHighlightsCard`.
     - `ProductivitySummary` is a pure computation model taking `[SavedItem]` (decoupled from SwiftData context or store).
     - `TodayProductivityHighlightsCard` renders the summary cards and handles Dynamic Type (`dynamicTypeSize.isAccessibilitySize` switching between `HStackLayout` and `VStackLayout`).

3. **What Stays in `HomeView.swift`**:
   - `HomeView` screen orchestration: Top header, main scroll view, navigation title, keyboard dismissal, and presentation sheets.
   - Sheet state bindings (`@State private var undoTarget: ResultTarget?`, `@State private var editingResult: ResultTarget?`, `@State private var selectedItemForDetail: SavedItem?`, `@State private var undoing = false`).
   - `OfflineStatusBanner`: Stays attached via `.safeAreaInset(edge: .top)` on `HomeView`.
   - `HeroRecordButtonContent` and `RecordingTimerBadge`: Private helper subviews specific to the Hero Button layout orchestration in `HomeView`.

4. **Access Control & Module Scope**:
   - In the `Musaidi` Xcode app target, all files share the internal module namespace.
   - Standard `internal` access (the default in Swift when no modifier is specified) allows `HomeView.swift` and `ProductivitySummaryTests.swift` (via `@testable import Musaidi`) to reference all extracted structs, types, and initializers without requiring `public`.
   - Providing explicit internal initializers for structs with property wrappers (like `QuickPromptChipsView` with `@FocusState.Binding`) prevents compiler memberwise synthesis ambiguity across compilation units.

5. **Project Regeneration Lifecycle**:
   - Creating `Musaidi/Views/Components/` and adding files will not break SPM `MusaidiCore` tests (since SPM does not compile `Musaidi/`), but running `python3 scripts/generate_project.py` is strictly required before any `xcodebuild` invocation so the new files appear in `project.pbxproj`.

---

## 3. Caveats

1. **Xcode Project Regeneration**: If a worker creates the files under `Musaidi/Views/Components/` and attempts to compile using `xcodebuild` without running `python3 scripts/generate_project.py`, the build will fail with `Cannot find 'AudioWaveformVisualizer' in scope`. The build script must always be executed right after creating the new files.
2. **FocusState Property Wrapper**: `@FocusState.Binding` requires SwiftUI on iOS 15+. In `QuickPromptChipsView.swift`, defining an explicit `init` with `_isFocused: FocusState<Bool>.Binding` and `_text: Binding<String>` ensures complete cross-file reliability.
3. **No Breaking Changes to `ProductivitySummary`**: `ProductivitySummaryTests.swift` tests `ProductivitySummary` directly with custom `now` and `calendar` parameters. The initializer and field signatures must remain identical.

---

## 4. Conclusion & Implementation Plan for Worker

### Target Files to Create
Create directory `Musaidi/Views/Components/` containing:
1. `Musaidi/Views/Components/WaveformVisualizer.swift`
2. `Musaidi/Views/Components/QuickPromptChipsView.swift`
3. `Musaidi/Views/Components/TodayProductivityHighlightsCard.swift`

### File Specifications

#### File 1: `Musaidi/Views/Components/WaveformVisualizer.swift`
- **Imports**: `import SwiftUI`
- **Types**:
  ```swift
  import SwiftUI

  struct AudioWaveformVisualizer: View {
      @Environment(\.accessibilityReduceMotion) private var reduceMotion
      private let recorder: AudioRecorder?
      private let explicitLevel: Float?
      private let explicitIsRecording: Bool

      private static let multipliers: [CGFloat] = [0.38, 0.60, 0.82, 1.00, 0.82, 0.60, 0.38]
      private static let exponents: [Double] = [1.20, 1.05, 0.95, 0.85, 0.95, 1.05, 1.20]

      @State private var ambientPhase: CGFloat = 0.0

      private let barWidth: CGFloat = 4.5
      private let barSpacing: CGFloat = 5.5
      private let minHeight: CGFloat = 6.0
      private let maxHeight: CGFloat = 38.0

      init(recorder: AudioRecorder) {
          self.recorder = recorder
          self.explicitLevel = nil
          self.explicitIsRecording = false
      }

      init(level: Float, isRecording: Bool = true) {
          self.recorder = nil
          self.explicitLevel = level
          self.explicitIsRecording = isRecording
      }

      private var level: Float {
          if let explicitLevel { return explicitLevel }
          return recorder?.audioLevel ?? 0.0
      }

      private var isRecording: Bool {
          if explicitLevel != nil { return explicitIsRecording }
          return recorder?.isRecording ?? false
      }

      var body: some View {
          let currentLevel = level
          HStack(spacing: barSpacing) {
              ForEach(0..<7, id: \.self) { index in
                  Capsule()
                      .fill(Color.white.opacity(index == 3 ? 1.0 : 0.88))
                      .frame(width: barWidth, height: barHeight(for: index, level: currentLevel))
                      .animation(
                          reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.65)
                              .delay(Double(abs(index - 3)) * 0.015),
                          value: currentLevel
                      )
              }
          }
          .frame(height: maxHeight)
          .accessibilityHidden(true)
          .onAppear {
              guard !reduceMotion else { return }
              withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                  ambientPhase = 1.0
              }
          }
      }

      private func barHeight(for index: Int, level: Float) -> CGFloat {
          guard isRecording else { return minHeight }
          let multiplier = Self.multipliers[index]
          let exponent = Self.exponents[index]
          let ambientOffset = (sin(ambientPhase * .pi + CGFloat(index) * 0.8) * 0.12 + 0.12) * multiplier
          let dynamicLevel = pow(Double(max(0.0, level)), exponent)
          let combined = max(CGFloat(dynamicLevel) * multiplier, ambientOffset)
          let clamped = min(max(combined, 0.0), 1.0)
          return minHeight + (maxHeight - minHeight) * clamped
      }
  }

  struct HeroBreathingHalo: View {
      @Environment(\.accessibilityReduceMotion) private var reduceMotion
      private let recorder: AudioRecorder?
      private let explicitLevel: Float?
      @State private var isBreathing = false

      private let baseRed = Color(red: 0.85, green: 0.22, blue: 0.28)

      init(recorder: AudioRecorder) {
          self.recorder = recorder
          self.explicitLevel = nil
      }

      init(level: Float) {
          self.recorder = nil
          self.explicitLevel = level
      }

      private var level: Float {
          if let explicitLevel { return explicitLevel }
          return recorder?.audioLevel ?? 0.0
      }

      var body: some View {
          let currentLevel = CGFloat(level)
          ZStack {
              RoundedRectangle(cornerRadius: 36)
                  .fill(baseRed)
                  .opacity(0.22 + 0.20 * Double(currentLevel) + (isBreathing ? 0.08 : 0.0))
                  .blur(radius: 18 + 8 * currentLevel)
                  .scaleEffect(1.03 + 0.04 * currentLevel + (isBreathing ? 0.02 : 0.0))

              RoundedRectangle(cornerRadius: 32)
                  .fill(baseRed)
                  .opacity(0.38 + 0.25 * Double(currentLevel) + (isBreathing ? 0.06 : 0.0))
                  .blur(radius: 8 + 4 * currentLevel)
                  .scaleEffect(1.01 + 0.02 * currentLevel + (isBreathing ? 0.01 : 0.0))
          }
          .allowsHitTesting(false)
          .onAppear {
              guard !reduceMotion else { return }
              withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                  isBreathing = true
              }
          }
      }
  }
  ```

#### File 2: `Musaidi/Views/Components/QuickPromptChipsView.swift`
- **Imports**: `import SwiftUI`
- **Types**:
  ```swift
  import SwiftUI

  struct QuickPromptChip: Identifiable, Sendable {
      let id: String
      let title: String
      let icon: String
      let prefix: String
      let hint: String

      static let allChips: [QuickPromptChip] = [
          QuickPromptChip(
              id: "reminder",
              title: "تذكير جديد",
              icon: "bell.badge",
              prefix: "ذكّرني ",
              hint: "تعبئة حقل النص ببدء تذكير جديد وتفعيل لوحة المفاتيح"
          ),
          QuickPromptChip(
              id: "idea",
              title: "فكرة سريعة",
              icon: "lightbulb",
              prefix: "فكرة: ",
              hint: "تعبئة حقل النص ببدء فكرة جديدة وتفعيل لوحة المفاتيح"
          ),
          QuickPromptChip(
              id: "note",
              title: "ملاحظة",
              icon: "note.text",
              prefix: "ملاحظة: ",
              hint: "تعبئة حقل النص ببدء ملاحظة جديدة وتفعيل لوحة المفاتيح"
          )
      ]
  }

  struct QuickPromptChipsView: View {
      @Binding var text: String
      @FocusState.Binding var isFocused: Bool
      let isRecording: Bool
      let canAccept: Bool

      init(
          text: Binding<String>,
          isFocused: FocusState<Bool>.Binding,
          isRecording: Bool,
          canAccept: Bool
      ) {
          self._text = text
          self._isFocused = isFocused
          self.isRecording = isRecording
          self.canAccept = canAccept
      }

      var body: some View {
          ScrollView(.horizontal, showsIndicators: false) {
              HStack(spacing: 8) {
                  ForEach(QuickPromptChip.allChips) { chip in
                      let isSelected = isChipSelected(chip)
                      Button {
                          apply(chip: chip)
                      } label: {
                          HStack(spacing: 6) {
                              Image(systemName: chip.icon)
                                  .font(.subheadline)
                              Text(chip.title)
                                  .font(.subheadline.weight(.medium))
                          }
                          .padding(.horizontal, 14)
                          .padding(.vertical, 8)
                          .frame(minHeight: 44)
                          .background(
                              isSelected ? Theme.action.opacity(0.15) : Theme.surface,
                              in: Capsule()
                          )
                          .overlay {
                              Capsule()
                                  .strokeBorder(
                                      isSelected ? Theme.action : Theme.border,
                                      lineWidth: isSelected ? 1.5 : 0.8
                                  )
                          }
                          .foregroundStyle(isSelected ? Theme.action : Theme.ink)
                      }
                      .buttonStyle(.plain)
                      .disabled(isRecording || !canAccept)
                      .accessibilityLabel(chip.title)
                      .accessibilityHint(chip.hint)
                  }
              }
              .padding(.horizontal, 2)
          }
      }

      private func isChipSelected(_ chip: QuickPromptChip) -> Bool {
          text.hasPrefix(chip.prefix)
      }

      private func apply(chip: QuickPromptChip) {
          Haptics.playSelection()
          let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

          if text.hasPrefix(chip.prefix) {
              isFocused = true
              return
          }

          let otherPrefixes = QuickPromptChip.allChips.map(\.prefix)
          if trimmed.isEmpty || otherPrefixes.contains(text) {
              text = chip.prefix
          } else {
              var remaining = text
              for p in otherPrefixes where remaining.hasPrefix(p) {
                  remaining.removeFirst(p.count)
                  break
              }
              text = chip.prefix + remaining
          }

          isFocused = true
      }
  }
  ```

#### File 3: `Musaidi/Views/Components/TodayProductivityHighlightsCard.swift`
- **Imports**: `import SwiftUI`
- **Types**:
  ```swift
  import SwiftUI

  struct ProductivitySummary {
      let dueCount: Int
      let completedCount: Int
      let overdueCount: Int
      let nextReminder: SavedItem?

      init(items: [SavedItem], now: Date = Date(), calendar: Calendar = .current) {
          let startOfDay = calendar.startOfDay(for: now)
          guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
              self.dueCount = 0
              self.completedCount = 0
              self.overdueCount = 0
              self.nextReminder = nil
              return
          }

          var due = 0
          var completed = 0
          var overdue = 0
          var upcoming: [SavedItem] = []

          for item in items where item.isReady && item.kind == .reminder {
              if let completedAt = item.completedAt {
                  if completedAt >= startOfDay && completedAt < endOfDay {
                      completed += 1
                  }
              } else if let dueDate = item.due {
                  if dueDate >= startOfDay && dueDate < endOfDay {
                      due += 1
                      if dueDate >= now {
                          upcoming.append(item)
                      }
                  } else if dueDate < startOfDay {
                      overdue += 1
                  }
              }
          }

          self.dueCount = due
          self.completedCount = completed
          self.overdueCount = overdue
          self.nextReminder = upcoming.sorted(by: { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }).first
      }
  }

  struct TodayProductivityHighlightsCard: View {
      @Environment(\.dynamicTypeSize) private var dynamicTypeSize
      let items: [SavedItem]

      init(items: [SavedItem]) {
          self.items = items
      }

      private var summary: ProductivitySummary {
          ProductivitySummary(items: items)
      }

      private var statsLayout: AnyLayout {
          dynamicTypeSize.isAccessibilitySize
              ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
              : AnyLayout(HStackLayout(spacing: 10))
      }

      var body: some View {
          let locale = Theme.locale
          VStack(alignment: .leading, spacing: 14) {
              HStack(spacing: 8) {
                  Image(systemName: "sparkles")
                      .font(.subheadline)
                      .foregroundStyle(Theme.blue)
                  Text("إنجاز اليوم")
                      .font(.headline)
                      .foregroundStyle(Theme.ink)
                  Spacer()
                  if summary.overdueCount > 0 {
                      HStack(spacing: 4) {
                          Image(systemName: "exclamationmark.triangle.fill")
                              .font(.caption2)
                          Text("\(summary.overdueCount.formatted(.number.locale(locale))) متأخرة")
                              .font(.caption2.weight(.bold))
                      }
                      .padding(.horizontal, 8)
                      .padding(.vertical, 4)
                      .background(Theme.warning.opacity(0.14), in: Capsule())
                      .foregroundStyle(Theme.warning)
                  }
              }

              statsLayout {
                  HStack(spacing: 10) {
                      Image(systemName: "bell.fill")
                          .foregroundStyle(Theme.blue)
                          .font(.title3)
                          .frame(width: 36, height: 36)
                          .background(Theme.blue.opacity(0.12), in: Circle())
                      VStack(alignment: .leading, spacing: 2) {
                          Text("\(summary.dueCount.formatted(.number.locale(locale)))")
                              .font(.title3.bold().monospacedDigit())
                              .foregroundStyle(Theme.ink)
                          Text("تذكيرات اليوم")
                              .font(.caption)
                              .foregroundStyle(.secondary)
                      }
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(10)
                  .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))

                  HStack(spacing: 10) {
                      Image(systemName: "checkmark.circle.fill")
                          .foregroundStyle(Theme.success)
                          .font(.title3)
                          .frame(width: 36, height: 36)
                          .background(Theme.success.opacity(0.12), in: Circle())
                      VStack(alignment: .leading, spacing: 2) {
                          Text("\(summary.completedCount.formatted(.number.locale(locale)))")
                              .font(.title3.bold().monospacedDigit())
                              .foregroundStyle(Theme.ink)
                          Text("أنجزت اليوم")
                              .font(.caption)
                              .foregroundStyle(.secondary)
                      }
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(10)
                  .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))
              }

              Divider()

              if let next = summary.nextReminder {
                  HStack(spacing: 8) {
                      Image(systemName: "clock")
                          .font(.caption)
                          .foregroundStyle(Theme.blue)
                      Text("القادم:")
                          .font(.caption.weight(.semibold))
                          .foregroundStyle(Theme.ink)
                      Text(next.title)
                          .font(.caption)
                          .foregroundStyle(Theme.ink)
                          .lineLimit(1)
                      Spacer(minLength: 4)
                      if let due = next.due {
                          Text(formatTime(due))
                              .font(.caption2.weight(.medium).monospacedDigit())
                              .foregroundStyle(.secondary)
                      }
                  }
                  .accessibilityElement(children: .combine)
                  .accessibilityLabel("التذكير القادم: \(next.title)، الساعة \(next.due.map(formatTime) ?? "")")
              } else if summary.dueCount == 0 && summary.completedCount > 0 {
                  HStack(spacing: 8) {
                      Image(systemName: "party.popper.fill")
                          .font(.caption)
                          .foregroundStyle(Theme.success)
                      Text("أنجزت جميع تذكيرات اليوم!")
                          .font(.caption.weight(.medium))
                          .foregroundStyle(Theme.success)
                  }
              } else {
                  HStack(spacing: 8) {
                      Image(systemName: "moon.stars")
                          .font(.caption)
                          .foregroundStyle(.secondary)
                      Text("لا توجد تذكيرات أخرى مجدولة لليوم")
                          .font(.caption)
                          .foregroundStyle(.secondary)
                  }
              }
          }
          .musaidiCard()
      }

      private func formatTime(_ date: Date) -> String {
          var style = Date.FormatStyle(locale: Theme.locale, calendar: Calendar(identifier: .gregorian))
          style = style.hour().minute()
          return date.formatted(style)
      }
  }
  ```

#### Changes to `Musaidi/Views/HomeView.swift`
- Remove lines 200–494 (`QuickPromptChip`, `QuickPromptChipsView`, `ProductivitySummary`, `TodayProductivityHighlightsCard`).
- Remove lines 588–723 (`AudioWaveformVisualizer`, `HeroBreathingHalo`).
- Keep lines 1–198 (`HomeView`), lines 496–525 (`OfflineStatusBanner`), lines 527–536 (`RecordingTimerBadge`), and lines 538–586 (`HeroRecordButtonContent`).
- Resulting `HomeView.swift` has clean structure:
  - Header & highlights
  - Hero record button container with `HeroBreathingHalo` background and `HeroRecordButtonContent` label (which calls `AudioWaveformVisualizer`)
  - `QuickPromptChipsView`
  - Text input card
  - Result, pending captures, and recent items
  - Safe area inset: `OfflineStatusBanner()`
  - Sheets: item editor, item detail, and undo confirmation dialog

### Sequential Execution Steps for Worker
1. Create directory `Musaidi/Views/Components/` if it does not already exist.
2. Write `Musaidi/Views/Components/WaveformVisualizer.swift`.
3. Write `Musaidi/Views/Components/QuickPromptChipsView.swift`.
4. Write `Musaidi/Views/Components/TodayProductivityHighlightsCard.swift`.
5. Edit `Musaidi/Views/HomeView.swift` to remove the extracted types.
6. Run `python3 scripts/generate_project.py` to regenerate `Musaidi.xcodeproj`. Verify terminal reports 28 app sources (up from 25).
7. Run `bash scripts/test_core.sh` to verify zero regression in core test suite.
8. Run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Musaidi.xcodeproj -scheme Musaidi -destination 'generic/platform=iOS' -jobs 1 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build` to verify clean compilation.

---

## 5. Verification Method

To independently verify the investigation findings and implementation readiness:

1. **Project Generation Verification**:
   ```bash
   python3 scripts/generate_project.py
   git diff Musaidi.xcodeproj/project.pbxproj
   ```
   *Expected result*: Demonstrates the project generator runs and will detect the new files under `Musaidi/Views/Components/`.

2. **Core Domain Test Verification**:
   ```bash
   bash scripts/test_core.sh
   ```
   *Expected result*: 186 tests pass across 20 test suites in under 1 second.

3. **Xcode Build Verification**:
   ```bash
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
       -project Musaidi.xcodeproj \
       -scheme Musaidi \
       -destination 'generic/platform=iOS' \
       -jobs 1 \
       CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
       build
   ```
   *Expected result*: `** BUILD SUCCEEDED **` with 0 compiler warnings/errors.

4. **ProductivitySummary Contract Invalidation Check**:
   Inspect `MusaidiTests/ProductivitySummaryTests.swift`. The test calls `ProductivitySummary(items: items, now: now, calendar: calendar)` and asserts `dueCount`, `completedCount`, `overdueCount`, `nextReminder`. Any signature discrepancy between `TodayProductivityHighlightsCard.swift` and `ProductivitySummaryTests.swift` would invalidate the extraction.

# Handoff Report: R-10 View Deduplication (`ProjectFilterBar` & `CustomSnoozeSheet`)

**Author:** teamwork_explorer_rm5_2  
**Date:** 2026-11-08  
**Working Directory:** `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm5_2/`  
**Target Milestone:** Milestone 5 (RM-5) — Presentation Modularity & Deduplication  

---

## 1. Observation

### 1.1 Duplicated Project Filter Chips (`A-W5`)
Direct inspection of `RemindersView.swift:167-199` and `LibraryView.swift:159-191` reveals verbatim identical code:

**`RemindersView.swift:167-199`:**
```swift
    private var projectFilterSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "كل المشاريع",
                    isSelected: selectedProject == nil
                ) {
                    selectedProject = nil
                }

                FilterChip(
                    title: "بدون مشروع",
                    isSelected: selectedProject == ""
                ) {
                    selectedProject = selectedProject == "" ? nil : ""
                }

                ForEach(projects) { project in
                    FilterChip(
                        title: project.name,
                        isSelected: selectedProject == project.name
                    ) {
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
```

**`LibraryView.swift:159-191`:**
```swift
    private var projectFilterSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "كل المشاريع",
                    isSelected: selectedProject == nil
                ) {
                    selectedProject = nil
                }

                FilterChip(
                    title: "بدون مشروع",
                    isSelected: selectedProject == ""
                ) {
                    selectedProject = selectedProject == "" ? nil : ""
                }

                ForEach(projects) { project in
                    FilterChip(
                        title: project.name,
                        isSelected: selectedProject == project.name
                    ) {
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
```

- Both views call this section under the exact same guard: `if !projects.isEmpty { projectFilterSection }` (`RemindersView.swift:63-65`, `LibraryView.swift:59-61`).
- Both views manage identical query state: `@Query(sort: \Project.name) private var projects: [Project]` and `@State private var selectedProject: String? = nil`.
- The semantics of `selectedProject: String?` are identical:
  - `nil` represents "All projects" ("كل المشاريع").
  - `""` (empty string) represents "No project / Unassigned" ("بدون مشروع").
  - `"Project Name"` represents a specific project filter.
- Current chips in both views lack accessibility traits (e.g. `.isSelected`) for VoiceOver screen readers.

### 1.2 Duplicated Custom Snooze Modal Sheet (`A-W6`)
Direct inspection of `RemindersView.swift:201-240` and `ItemRow.swift:204-229` reveals duplicated sheet logic:

**`RemindersView.swift:201-240`:**
```swift
    @ViewBuilder
    private func snoozeSheet(for item: SavedItem) -> some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("الموعد الجديد", selection: $snoozeDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Theme.locale)

                    Button("تأجيل التذكير") {
                        Haptics.playSelection()
                        Task {
                            var draft = item.draft
                            draft.due = snoozeDate
                            if await store.save(id: item.id, draft: draft) {
                                snoozingItem = nil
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
                    Button("إغلاق") { snoozingItem = nil }
                        .disabled(store.isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(store.isSaving)
    }
```

**`ItemRow.swift:204-229`:**
```swift
        .sheet(isPresented: $snoozingCustom) {
            NavigationStack {
                Form {
                    Section {
                        DatePicker("الموعد الجديد", selection: $snoozeDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .environment(\.locale, Theme.locale)

                        Button("تأجيل التذكير") {
                            snooze(to: snoozeDate)
                            snoozingCustom = false
                        }
                        .frame(minHeight: 44)
                        .disabled(store.isBusy || snoozeDate <= Date())

                        if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
                    }
                    .listRowBackground(Theme.surface)
                }
                .musaidiSheetStyle()
                .listRowSeparatorTint(Theme.border)
                .navigationTitle("تأجيل")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { snoozingCustom = false }.disabled(store.isSaving) } }
            }
            .presentationDetents([.medium, .large])
            .interactiveDismissDisabled(store.isSaving)
        }
```

- **Discrepancy observed:**
  1. `RemindersView` awaits `store.save(id:draft:)` and only dismisses if saving succeeds (`if await store.save(...) { snoozingItem = nil }`). If save fails, the sheet stays open and displays `store.errorMessage`.
  2. `ItemRow` fires `snooze(to: snoozeDate)` asynchronously in a detached Task and immediately sets `snoozingCustom = false`, dismissing before the network/database save completes. As a result, line 218 (`if let error = store.errorMessage`) in `ItemRow` is never seen by the user on failure.
  3. Both views independently track `@State private var snoozeDate = Date().addingTimeInterval(3600)` and calculate `snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)` at the point of presentation.

### 1.3 Project Generator Behavior (`scripts/generate_project.py`)
Direct inspection of `scripts/generate_project.py:29`:
```python
app_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'Musaidi').rglob('*.swift'))
```
- The generator already uses recursive globbing (`rglob('*.swift')`) under `Musaidi/`.
- Tested in terminal: `python3 -c "from pathlib import Path; root = Path('.'); print(len(list((root / 'Musaidi').rglob('*.swift'))))"` returns 24 files.
- Any new component file placed in `Musaidi/Views/Components/*.swift` is automatically detected and added to PBXFileReference, PBXBuildFile, and PBXGroup without modifying `scripts/generate_project.py`.

---

## 2. Logic Chain

1. **Step 1 — Zero Divergence in Filter Bar:** Because `RemindersView:167-199` and `LibraryView:159-191` are 100% character-for-character identical, extracting `ProjectFilterBar` into a single reusable component introduces zero regression risk.
2. **Step 2 — Superior Dismissal Protocol for Snooze:** In `ItemRow`, immediate dismissal prevents error handling when storage or notification scheduling fails. Adopting `RemindersView`'s pattern (awaiting `store.save` and checking return value before dismiss) inside `CustomSnoozeSheet` fixes this defect in `ItemRow` while preserving `RemindersView`'s robustness.
3. **Step 3 — State Encapsulation:** In both callers, `@State private var snoozeDate` and `max(item.due ?? Date(), Date()).addingTimeInterval(3600)` are pure boilerplate. Initializing `@State private var snoozeDate` inside `CustomSnoozeSheet.init(item:)` completely removes state pollution and boilerplate from caller views.
4. **Step 4 — SwiftUI List Row Modifiers:** In SwiftUI, attaching `.listRowInsets`, `.listRowBackground`, and `.listRowSeparator` to the outermost container of `ProjectFilterBar` ensures that whenever it is rendered inside a `List` (as in `RemindersView` and `LibraryView`), it renders seamlessly as an edge-to-edge transparent horizontal chip row. Gating with `if !projects.isEmpty { ProjectFilterBar(...) }` at call sites prevents SwiftUI `List` from rendering empty zero-height row cells.
5. **Step 5 — Accessibility Upgrades:** VoiceOver users previously had no auditory confirmation of which chip was selected. Adding `.accessibilityAddTraits(isSelected ? [.isSelected] : [])` and descriptive Arabic accessibility hints solves this accessibility gap cleanly.

---

## 3. Caveats

1. **Call-site gating:** Callers must retain `if !projects.isEmpty { ProjectFilterBar(...) }`. If `ProjectFilterBar` is invoked when `projects.isEmpty`, rendering an empty view inside a SwiftUI `List` can produce an empty row spacer on certain iOS versions.
2. **Module Access Level:** Since `Musaidi` is an app target, structs `ProjectFilterBar` and `CustomSnoozeSheet` should use standard `internal` (default Swift) visibility. They do not need `public`.
3. **Preserving preset snoozes in `ItemRow`:** `ItemRow` offers presets ("بعد ساعة", "مساء اليوم", "صباح الغد") in addition to "تاريخ مخصص...". `ItemRow`'s `snooze(to:)` helper method should be preserved for presets, while "تاريخ مخصص..." delegates to `CustomSnoozeSheet(item: item)`.

---

## 4. Conclusion & Concrete Design Specifications

### Component 1: `Musaidi/Views/Components/ProjectFilterBar.swift`

```swift
import SwiftUI
import SwiftData

/// A reusable horizontal project filter chip row with VoiceOver accessibility and Arabic RTL support.
struct ProjectFilterBar: View {
    let projects: [Project]
    @Binding var selectedProject: String?
    var onSelect: ((String?) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "كل المشاريع",
                    isSelected: selectedProject == nil
                ) {
                    selectedProject = nil
                    onSelect?(nil)
                }
                .accessibilityLabel("كل المشاريع")
                .accessibilityAddTraits(selectedProject == nil ? [.isSelected] : [])
                .accessibilityHint("عرض جميع العناصر دون تصفية")

                FilterChip(
                    title: "بدون مشروع",
                    isSelected: selectedProject == ""
                ) {
                    let next = selectedProject == "" ? nil : ""
                    selectedProject = next
                    onSelect?(next)
                }
                .accessibilityLabel("بدون مشروع")
                .accessibilityAddTraits(selectedProject == "" ? [.isSelected] : [])
                .accessibilityHint("عرض العناصر غير المرتبطة بمشروع")

                ForEach(projects) { project in
                    FilterChip(
                        title: project.name,
                        isSelected: selectedProject == project.name
                    ) {
                        let next = selectedProject == project.name ? nil : project.name
                        selectedProject = next
                        onSelect?(next)
                    }
                    .accessibilityLabel(project.name)
                    .accessibilityAddTraits(selectedProject == project.name ? [.isSelected] : [])
                    .accessibilityHint("تصفية العناصر حسب مشروع \(project.name)")
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("تصفية المشاريع")
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}
```

---

### Component 2: `Musaidi/Views/Components/CustomSnoozeSheet.swift`

```swift
import SwiftUI
import MusaidiCore

/// A reusable modal sheet allowing the user to select a custom snooze date and time.
struct CustomSnoozeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    let item: SavedItem
    var onSnooze: ((Date) async -> Void)? = nil

    @State private var snoozeDate: Date

    init(item: SavedItem, onSnooze: ((Date) async -> Void)? = nil) {
        self.item = item
        self.onSnooze = onSnooze
        let initial = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
        _snoozeDate = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(
                        "الموعد الجديد",
                        selection: $snoozeDate,
                        in: Date()...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .environment(\.locale, Theme.locale)
                    .accessibilityLabel("اختيار موعد التذكير الجديد")

                    Button("تأجيل التذكير") {
                        Haptics.playSelection()
                        Task {
                            if let onSnooze {
                                await onSnooze(snoozeDate)
                                dismiss()
                            } else {
                                var draft = item.draft
                                draft.due = snoozeDate
                                if await store.save(id: item.id, draft: draft) {
                                    dismiss()
                                }
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(store.isBusy || snoozeDate <= Date())
                    .accessibilityLabel("تأجيل التذكير إلى \(Theme.date(snoozeDate))")
                    .accessibilityHint("يحفظ الموعد الجديد ويعيد جدولة الإشعار")

                    if let error = store.errorMessage {
                        Text(error)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .musaidiSheetStyle()
            .listRowSeparatorTint(Theme.border)
            .navigationTitle("تأجيل")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") {
                        dismiss()
                    }
                    .disabled(store.isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(store.isSaving)
    }
}
```

---

### Call-Site Migration Plan

#### 1. `Musaidi/Views/RemindersView.swift`
1. Remove `@State private var snoozeDate = Date().addingTimeInterval(3600)` (line 16).
2. At line 64, replace:
   ```swift
   if !projects.isEmpty {
       projectFilterSection
   }
   ```
   with:
   ```swift
   if !projects.isEmpty {
       ProjectFilterBar(projects: projects, selectedProject: $selectedProject)
   }
   ```
3. At lines 114-123 (swipe action), remove line 115 `snoozeDate = ...`:
   ```swift
   if !finished && item.completedAt == nil {
       Button {
           snoozingItem = item
       } label: {
           Label("تأجيل", systemImage: "clock.arrow.circlepath")
       }
       .tint(Theme.warning)
       .accessibilityLabel("تأجيل \(item.title)")
   }
   ```
4. At line 148, replace:
   ```swift
   .sheet(item: $snoozingItem) { item in
       snoozeSheet(for: item)
   }
   ```
   with:
   ```swift
   .sheet(item: $snoozingItem) { item in
       CustomSnoozeSheet(item: item)
   }
   ```
5. Remove `projectFilterSection` (lines 167-199).
6. Remove `snoozeSheet(for:)` (lines 201-240).

#### 2. `Musaidi/Views/LibraryView.swift`
1. At line 60, replace:
   ```swift
   if !projects.isEmpty {
       projectFilterSection
   }
   ```
   with:
   ```swift
   if !projects.isEmpty {
       ProjectFilterBar(projects: projects, selectedProject: $selectedProject)
   }
   ```
2. Remove `projectFilterSection` (lines 159-191).

#### 3. `Musaidi/Views/ItemRow.swift`
1. Remove `@State private var snoozeDate = Date().addingTimeInterval(3600)` (line 13).
2. In `snoozeMenu` (lines 71-79), simplify custom date button:
   ```swift
   Button {
       snoozingCustom = true
   } label: {
       Label("تاريخ مخصص...", systemImage: "calendar")
   }
   .accessibilityLabel("اختيار تاريخ ووقت مخصص")
   ```
3. Replace lines 204-229 with:
   ```swift
   .sheet(isPresented: $snoozingCustom) {
       CustomSnoozeSheet(item: item)
   }
   ```

---

## 5. Verification Method

### 5.1 Unit Tests (`MusaidiTests/ComponentDeduplicationTests.swift`)
The worker should add unit tests validating:
1. `ProjectFilterBar`:
   - Instantiation with mock projects in an in-memory SwiftData container.
   - Hierarchy dump checking for "كل المشاريع", "بدون مشروع", and project names.
   - Binding updates when selection changes.
   - Hosting controller layout cycle (`UIHostingController(rootView: bar)`).
2. `CustomSnoozeSheet`:
   - Instantiation with `SavedItem`.
   - Verification that `snoozeDate` default evaluates to `max(due, now) + 1 hour`.
   - Hierarchy dump checking for "تأجيل", "الموعد الجديد", "تأجيل التذكير", "إغلاق".
   - Hosting controller layout cycle.

### 5.2 Verification Commands
1. Run project generator to include new components in Xcode project:
   ```bash
   python3 scripts/generate_project.py
   ```
2. Run SPM core test suite:
   ```bash
   bash scripts/test_core.sh
   ```
3. Run Xcodebuild test suite:
   ```bash
   xcodebuild test -project Musaidi.xcodeproj -scheme Musaidi -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:MusaidiTests -disable-concurrent-testing
   ```
   *(Note: Remember local machine constraint: Apple M1 8GB RAM, run builds sequentially without concurrent processes).*

### 5.3 Invalidation Conditions
- Any compile error referencing missing symbols (`FilterChip`, `SavedItem`, `Project`, `Theme`).
- Blank or phantom row appearing in `RemindersView` or `LibraryView` when projects list is empty.
- Custom snooze failing to reschedule or save due date.
- Failure of VoiceOver accessibility label or selected trait to announce on filter chips.

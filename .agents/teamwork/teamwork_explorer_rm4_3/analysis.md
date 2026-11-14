# Analysis: R-16 Resilient Checklist Reconciliation in `acceptContentEdit`

## 1. Executive Summary

In Musaidi, users can initiate voice edits ("تنقيح" / microphone command) on saved notes and checklists. Currently, `AppStore.acceptContentEdit` (`Musaidi/Services/AppStore.swift:673-677`) enforces a rigid equality check:
```swift
guard item.draft == session.baseline else {
    errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."
    return false
}
```
If a user checks off a checklist item (`- [ ] ` -> `- [x] `) while the voice edit session is in flight (recording, processing via Gemini, or waiting on the preview sheet), `item.draft` no longer equals `session.baseline`. As a result, accepting the edit fails and discards the AI's proposal.

This analysis details:
1. Why the current behavior creates severe UX friction.
2. The mathematical and structural conditions for determining when two drafts differ **only** in checklist checkmark states.
3. How to safely apply a three-way merge using `ContentEdit.preservingChecks(from:cleanup:)` to reconcile the user's latest checkbox states with the AI candidate.
4. Comprehensive test specifications for pure Swift unit testing in `MusaidiCoreTests` and integration testing in `MusaidiTests`.

---

## 2. Problem Statement & Codebase Observations

### 2.1 The Current Implementation (`AppStore.swift:673-677`)

```swift
func acceptContentEdit(_ item: SavedItem) async -> Bool {
    guard !isBusy, !recorder.isRecording, let session = contentSession(item), let edit = session.candidate else { return false }
    guard item.draft == session.baseline else {
        errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."; return false
    }
    // ...
}
```

### 2.2 Data Models Involved

1. **`SavedItem` (`Musaidi/Models/Models.swift:46-87`):**
   ```swift
   @Model final class SavedItem {
       @Attribute(.unique) var id: UUID
       var createdAt: Date
       var transcript: String
       var kindRaw: String
       var title: String
       var project: String?
       var due: Date?
       var completedAt: Date?
       var isReady: Bool
       var notes: String?
       var editData: Data?

       var draft: ItemDraft {
           ItemDraft(transcript: transcript, kind: kind, title: title, project: project, due: due, notes: notes)
       }
   }
   ```

2. **`ItemDraft` (`Sources/MusaidiCore/Proposal.swift:102-113`):**
   ```swift
   public struct ItemDraft: Codable, Equatable, Sendable {
       public var transcript: String
       public var kind: ItemKind
       public var title: String
       public var project: String?
       public var due: Date?
       public var notes: String?
   }
   ```

3. **`ContentSession` (`Musaidi/Models/Models.swift:167-175`):**
   ```swift
   struct ContentSession: Codable {
       var baseline: ItemDraft
       var candidate: ContentEdit?
       var command: String
       var audioFilename: String?
       var history: [String] = []
       var requestedAt: Date = Date()
       var error: String?
   }
   ```

4. **`toggleChecklist` (`Musaidi/Services/AppStore.swift:591-603`):**
   ```swift
   func toggleChecklist(_ item: SavedItem, line: Int) {
       guard !isBusy else { return }
       var lines = (item.notes ?? item.displayNotes ?? "").components(separatedBy: .newlines)
       guard lines.indices.contains(line) else { return }
       let indentation = String(lines[line].prefix(while: { $0.isWhitespace }))
       let value = lines[line].trimmed
       switch MarkdownBlock.parse(value) {
       case .check(let text, let checked): lines[line] = indentation + (checked ? "- [ ] " : "- [x] ") + text
       default: return
       }
       item.notes = lines.joined(separator: "\n")
       do { try persist(); Haptics.playSelection() } catch { errorMessage = error.localizedDescription }
   }
   ```

---

## 3. UX Friction Analysis: The Concurrency Problem

### 3.1 Step-by-Step Failure Scenario

1. **User context:** A user has a shopping list:
   ```markdown
   - [ ] حليب
   - [ ] بيض
   - [ ] خبز
   ```
2. **Initiation (T0):** The user taps the microphone button to dictate an addition: "أضف جبنة بيضاء إلى القائمة".
   - `startContentEdit(item, voice: true)` runs.
   - `session.baseline` is recorded as `item.draft` (`notes` has `- [ ] حليب\n- [ ] بيض\n- [ ] خبز`).
3. **In-Flight Action (T1):** While the recording is underway or while Gemini processes the prompt, or while the `ContentEditPreview` sheet is visible, the user is walking down the supermarket aisle and puts milk in their cart. They tap the checkbox for `حليب`.
   - `toggleChecklist(item, line: 0)` executes.
   - `item.notes` becomes `- [x] حليب\n- [ ] بيض\n- [ ] خبز`.
   - SwiftData persists `item.notes`.
4. **AI Generation (T2):** Gemini finishes processing.
   - Candidate proposed:
     ```markdown
     - [ ] حليب
     - [ ] بيض
     - [ ] خبز
     - [ ] جبنة بيضاء
     ```
5. **Acceptance Attempt (T3):** The user taps "قبول" (Accept) on the edit sheet.
   - `acceptContentEdit(item)` executes.
   - `guard item.draft == session.baseline` compares `item.draft` with `session.baseline`.
   - Because `item.draft.notes` has `- [x] حليب` while `session.baseline.notes` has `- [ ] حليب`, `item.draft == session.baseline` evaluates to `false`!
   - `errorMessage` is set to `"تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."`
   - The edit is rejected and not applied.

### 3.2 Impact
- **Loss of user work:** The user must reject the edit proposal, re-record their voice request, and wait again.
- **Frustration:** The user did not modify the text or metadata; they merely completed a routine checklist action.
- **Inconsistent feedback:** The app allows checklist interaction while an edit is in preview, but crashes against this guard upon acceptance.

---

## 4. Technical Solution Design

### 4.1 Requirements for Safe Reconciliation
To eliminate this friction while retaining strict concurrency safety for actual conflicting edits:
1. **Detect Checklist-Only Differences:** Verify that `item.draft` and `session.baseline` differ *strictly and exclusively* in the checkmark states (`- [ ] ` vs `- [x] ` / `- [X] `) of their checklist lines.
2. **Strict Conflict Rejection on Core Fields:** If `transcript`, `kind`, `title`, `project`, `due`, or non-checklist text within `notes` was modified, reject with the conflict error.
3. **Three-Way Merge:** Use `session.candidate.preservingChecks(from: item.notes ?? item.transcript, cleanup: false)` to merge the user's latest checkmark states into the AI candidate before saving.

### 4.2 Algorithm: Verifying Differences are ONLY Checklist Checkmarks

We place this helper directly on `ItemDraft` in `Sources/MusaidiCore/Proposal.swift`:

```swift
extension ItemDraft {
    /// Returns `true` if `self` and `baseline` are identical except possibly for
    /// checklist checkmark states (`- [ ] ` vs `- [x] ` / `- [X] `) in their notes.
    public func hasOnlyChecklistModifications(from baseline: ItemDraft) -> Bool {
        // Core metadata fields must match exactly
        guard transcript == baseline.transcript,
              kind == baseline.kind,
              title == baseline.title,
              project == baseline.project,
              due == baseline.due else {
            return false
        }

        // Fast-path: identical notes
        if notes == baseline.notes { return true }

        let currentNotes = notes ?? ""
        let baselineNotes = baseline.notes ?? ""

        return Self.notesHaveOnlyChecklistModifications(currentNotes, baselineNotes)
    }

    /// Compares two note strings line-by-line to ensure they differ only in checklist checkmark states.
    public static func notesHaveOnlyChecklistModifications(_ a: String, _ b: String) -> Bool {
        if a == b { return true }

        let aLines = a.components(separatedBy: .newlines)
        let bLines = b.components(separatedBy: .newlines)
        guard aLines.count == bLines.count else { return false }

        for (aLine, bLine) in zip(aLines, bLines) {
            if aLine == bLine { continue }

            let aBlock = MarkdownBlock.parse(aLine)
            let bBlock = MarkdownBlock.parse(bLine)

            switch (aBlock, bBlock) {
            case (.check(let aText, _), .check(let bText, _)):
                // Line text must match exactly
                guard aText == bText else { return false }
                // Leading indentation must match exactly
                let aIndent = aLine.prefix(while: { $0.isWhitespace })
                let bIndent = bLine.prefix(while: { $0.isWhitespace })
                guard aIndent == bIndent else { return false }
            default:
                // Any difference outside of checkbox states is a structural/textual conflict
                return false
            }
        }

        return true
    }
}
```

#### Why this algorithm is robust:
- **Exact Line Count:** `toggleChecklist` never adds or removes lines. If lines were added or removed, `aLines.count == bLines.count` fails.
- **Indentation Preserved:** Indented subtasks (e.g. `  - [ ] بند فرعي`) retain identical leading whitespace.
- **Text Identity:** The item text parsed by `MarkdownBlock.parse` must match character-for-character.
- **Non-checklist Lines Protected:** If a paragraph, heading, or bullet was changed, `switch (aBlock, bBlock)` enters `default` and returns `false`.

### 4.3 Three-Way Merge Using `preservingChecks(from:cleanup:)`

`ContentEdit.preservingChecks(from:cleanup:)` already exists in `Sources/MusaidiCore/Proposal.swift:223-250`:
```swift
public func preservingChecks(from original: String, cleanup: Bool) throws -> ContentEdit {
    let old: [(String, Bool)] = original.components(separatedBy: .newlines).compactMap {
        if case .check(let text, let checked) = MarkdownBlock.parse($0) { return (text, checked) }
        return nil
    }
    var used = Set<Int>()
    var index = 0
    let lines = try notes.components(separatedBy: .newlines).map { line -> String in
        guard case .check(let text, _) = MarkdownBlock.parse(line) else { return line }
        defer { index += 1 }
        let origin: Int
        if let checklistOrigins {
            guard checklistOrigins.indices.contains(index) else { throw InputError.invalidFields }
            origin = checklistOrigins[index]
        } else {
            origin = old.indices.first { !used.contains($0) && old[$0].0 == text } ?? -1
        }
        guard origin == -1 || old.indices.contains(origin), origin == -1 || used.insert(origin).inserted else {
            throw InputError.invalidFields
        }
        let checked = origin >= 0 ? old[origin].1 : false
        let indent = String(line.prefix(while: { $0.isWhitespace }))
        return indent + (checked ? "- [x] " : "- [ ] ") + text
    }
    if let checklistOrigins, index != checklistOrigins.count { throw InputError.invalidFields }
    if cleanup, used.count != old.count { throw InputError.invalidFields }
    return ContentEdit(title: title, notes: lines.joined(separator: "\n"))
}
```

When called with `cleanup: false`:
1. It reads all `(text, checked)` tuples from `item.notes`.
2. For every checklist line in the candidate `edit.notes`, it looks up matching text in `old`.
3. If found, it applies the latest check state (`- [x]` or `- [ ]`).
4. If not found (a brand-new item added by the AI), it keeps it unchecked (`- [ ]`).
5. Because `cleanup: false`, omitted items do not trigger an error.

### 4.4 Updated `AppStore.acceptContentEdit`

```swift
func acceptContentEdit(_ item: SavedItem) async -> Bool {
    guard !isBusy, !recorder.isRecording, let session = contentSession(item), var edit = session.candidate else { return false }

    // Reconcile checklist state if item draft was modified while session was in flight
    if item.draft != session.baseline {
        guard item.draft.hasOnlyChecklistModifications(from: session.baseline) else {
            errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."
            return false
        }
        let sourceNotes = item.notes ?? item.displayNotes ?? item.transcript
        do {
            edit = try edit.preservingChecks(from: sourceNotes, cleanup: false)
        } catch {
            errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."
            return false
        }
    }

    isAssisting = true
    defer { isAssisting = false }
    do {
        if edit.title != item.title, item.kind == .reminder, item.completedAt == nil, let due = item.due, due > Date() {
            try await notifications.schedule(id: item.id, title: edit.title, due: due)
        }
        item.title = edit.title; item.notes = edit.notes; item.editData = nil
        do { try persist() }
        catch {
            if item.kind == .reminder, item.completedAt == nil, let due = item.due, due > Date() {
                try? await notifications.schedule(id: item.id, title: session.baseline.title, due: due)
            }
            throw error
        }
        try AudioFiles.remove(session.audioFilename)
        return true
    } catch { errorMessage = error.localizedDescription; return false }
}
```

---

## 5. Invariant and Edge Case Analysis

| Scenario | Input | Expected Outcome | Rationale |
|---|---|---|---|
| **No modifications** | `item.draft == session.baseline` | Accepted without reconciliation | Fast-path equality bypasses merging. |
| **Checkmark toggle** | `- [ ] حليب` -> `- [x] حليب` | Accepted; candidate merged | Checkmark state preserved into candidate. |
| **Multiple toggles** | Multiple lines toggled | Accepted; all toggles merged | Every line evaluated and merged. |
| **Indented subtasks** | `  - [ ] فرعي` -> `  - [x] فرعي` | Accepted; indentation preserved | Leading whitespace preserved verbatim. |
| **Case variation** | `- [x] ` vs `- [X] ` | Accepted | `MarkdownBlock.parse` handles both `x` and `X`. |
| **AI added new item** | Baseline has 2 items; candidate has 3 | Accepted; new item unchecked | `preservingChecks(cleanup: false)` assigns `origin = -1` (unchecked). |
| **AI removed item** | Baseline has 3 items; candidate has 2 | Accepted; remaining merged | `cleanup: false` does not require all old items to be present. |
| **AI reordered items** | Items in candidate are in different order | Accepted; checkmarks follow item text | Matching uses text lookup in `old`. |
| **Title edited by user** | `item.title` changed | Rejected with conflict error | `title == baseline.title` guard prevents silent overwrite. |
| **Due date edited** | `item.due` changed | Rejected with conflict error | Concurrency conflict guard holds. |
| **Kind changed** | `item.kind` changed | Rejected with conflict error | Concurrency conflict guard holds. |
| **Note text edited** | `- [ ] حليب` -> `- [ ] حليب طازج` | Rejected with conflict error | `aText == bText` fails; prevents overwriting user's manual edits. |
| **Line added by user** | User typed extra line in notes | Rejected with conflict error | `aLines.count == bLines.count` fails. |
| **Nil notes baseline** | `baseline.notes == nil`, user toggled | Reconciled via `displayNotes` fallback | `item.notes ?? item.displayNotes ?? item.transcript` handles nil cleanly. |

---

## 6. Implementation Patch Plan

### File 1: `Sources/MusaidiCore/Proposal.swift`
Add `hasOnlyChecklistModifications(from:)` and `notesHaveOnlyChecklistModifications(_:_:)` to `extension ItemDraft`.

### File 2: `Musaidi/Services/AppStore.swift`
Update `acceptContentEdit` lines 674-678 to evaluate `item.draft.hasOnlyChecklistModifications(from: session.baseline)` and call `edit.preservingChecks(from: sourceNotes, cleanup: false)`.

### File 3: `Tests/MusaidiCoreTests/ProposalTests.swift`
Add `@Suite struct ItemDraftReconciliationTests` testing all permutations of checkmark preservation, indentation, textual conflicts, and metadata differences.

### File 4: `MusaidiTests/PersistenceTests.swift`
Update `editPreviewRejectAndStaleAcceptance` line 314 from:
```swift
#expect(!(await store.acceptContentEdit(item)))
```
to verify that accepting with toggled checklist SUCCEEDS and preserves both toggled items and new candidate items:
```swift
#expect(await store.acceptContentEdit(item))
#expect(item.notes == "- [x] الأول\n- [x] الثاني\n- [ ] الثالث")
```
Add explicit conflict rejection tests for title, due date, and note text modifications.

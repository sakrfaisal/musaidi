# Handoff Report: R-16 Resilient Checklist Reconciliation in `acceptContentEdit`

## 1. Observation

1. **Rigid Concurrency Guard in `acceptContentEdit`:**
   File: `Musaidi/Services/AppStore.swift:673-678`
   ```swift
   func acceptContentEdit(_ item: SavedItem) async -> Bool {
       guard !isBusy, !recorder.isRecording, let session = contentSession(item), let edit = session.candidate else { return false }
       guard item.draft == session.baseline else {
           errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."; return false
       }
       // ...
   ```
   `item.draft` is compared against `session.baseline` using strict `ItemDraft == ItemDraft` equality.

2. **Checklist Toggle Behavior in UI:**
   File: `Musaidi/Services/AppStore.swift:591-603`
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
   Toggling a checklist item updates `item.notes` and persists to SwiftData.

3. **Checklist Parsing and Preservation Logic in `MusaidiCore`:**
   File: `Sources/MusaidiCore/Proposal.swift:223-250`
   `ContentEdit.preservingChecks(from:cleanup:)` parses `- [ ]` and `- [x]` lines from an original text string and maps checkmark states to corresponding items in `self.notes`. With `cleanup: false`, it allows items to be added or omitted without throwing errors.
   File: `Sources/MusaidiCore/Proposal.swift:274-285`
   `MarkdownBlock.parse(_:)` parses lines into `.check(text, isChecked)`, `.heading`, `.bullet`, `.numbered`, or `.paragraph`.

4. **Existing Test Expecting Stale Failure on Checklist Toggle:**
   File: `MusaidiTests/PersistenceTests.swift:312-316`
   ```swift
   await store.startContentEdit(item, voice: false)
   store.toggleChecklist(item, line: 1)
   #expect(!(await store.acceptContentEdit(item)))
   #expect(item.notes?.contains("- [x] الثاني") == true)
   ```
   The existing persistence test explicitly verifies the legacy, rigid behavior where checking off a list item forces `acceptContentEdit` to return `false`.

5. **Test Baseline Command & Result:**
   Command: `bash scripts/test_core.sh`
   Result: `✔ Test run with 167 tests in 19 suites passed after 0.464 seconds.`

---

## 2. Logic Chain

1. **Tracing Concurrency Conflict on Toggle (from Observations 1 & 2):**
   When `startContentEdit` is invoked, `session.baseline` captures `item.draft`. If the user subsequently taps a checklist item in the UI, `toggleChecklist` updates `item.notes` in storage (`- [ ] ` -> `- [x] `). Consequently, `item.draft.notes != session.baseline.notes`. When the user taps "قبول" in `ContentEditPreview`, the guard `item.draft == session.baseline` fails, setting `errorMessage = "تغيّر العنصر منذ بدء التعديل..."` and returning `false`. The AI-generated candidate edit is discarded.

2. **Safe Disambiguation of Benign Checklist Toggles vs Destructive Edits (from Observations 1, 2, and 3):**
   A user edit is benign if and only if:
   - All core draft metadata (`transcript`, `kind`, `title`, `project`, `due`) are unchanged between `item.draft` and `session.baseline`.
   - The notes have identical line counts, and each line either is identical or both lines are `.check` lines with identical item text and identical indentation, differing solely in `isChecked`.
   Any other modification (e.g. title changes, due date updates, added/deleted notes lines, modified wording) constitutes a conflicting edit and must be rejected.

3. **Applying Three-Way Reconciliation (from Observations 2 & 3):**
   When `item.draft` differs from `session.baseline` only in checklist states, the user's latest states can be merged into `session.candidate` using:
   ```swift
   let sourceNotes = item.notes ?? item.displayNotes ?? item.transcript
   edit = try edit.preservingChecks(from: sourceNotes, cleanup: false)
   ```
   This updates the candidate's notes to reflect all checkboxes checked by the user during the session while preserving new items added by the AI and maintaining conflict safety.

4. **Test Harmonization (from Observations 4 & 5):**
   The legacy test `MusaidiTests/PersistenceTests.swift:314` must be updated to expect `acceptContentEdit` to succeed (`#expect(await store.acceptContentEdit(item))`), and new tests must be added to cover:
   - Successful reconciliation with preserved checkmark states.
   - Strict conflict rejection when title, due date, kind, or note text is concurrently modified.
   - Pure unit tests in `Tests/MusaidiCoreTests/ProposalTests.swift` for `ItemDraft.hasOnlyChecklistModifications(from:)`.

---

## 3. Caveats

1. **Asynchronous Edge Conditions:** If a user edits notes via free-form text input (e.g. typing in an edit sheet) while a voice edit is running, this algorithm correctly treats it as a non-reconcilable conflict. Only checkbox toggles produced by `toggleChecklist` (or programmatic toggles with identical text) are reconciled.
2. **Duplicate Checklist Item Names:** If a checklist contains two identical lines (e.g. `- [ ] تفاح` appearing twice), `preservingChecks` associates checkmarks sequentially. This is deterministic and matches existing behavior in `Proposal.swift`.
3. **Read-Only Scope:** In accordance with explorer constraints, no source files in `Musaidi/`, `Sources/`, or `Tests/` have been modified during this investigation.

---

## 4. Conclusion

R-16 can be implemented cleanly and with zero breaking changes to existing architecture by:
1. Adding `hasOnlyChecklistModifications(from:)` and `notesHaveOnlyChecklistModifications(_:_:)` to `ItemDraft` in `Sources/MusaidiCore/Proposal.swift`.
2. Updating `AppStore.acceptContentEdit` in `Musaidi/Services/AppStore.swift:673-678` to evaluate `item.draft.hasOnlyChecklistModifications(from: session.baseline)` and reconcile via `edit.preservingChecks(from: sourceNotes, cleanup: false)`.
3. Updating `PersistenceTests.swift` and adding comprehensive unit test suites in `ProposalTests.swift`.

---

## 5. Verification Method

### 5.1 Independent Verification Commands

1. **Verify Core SPM Suite:**
   ```bash
   bash scripts/test_core.sh
   ```
   Confirms that all 167 existing core unit tests pass.

2. **Verify Proposed Logic via Standalone Swift Script:**
   The implementer can verify the reconciliation algorithm against test cases without building the full iOS app:
   ```bash
   swift -e '
   import MusaidiCore
   let d1 = ItemDraft(transcript: "t", kind: .note, title: "Title", project: nil, due: nil, notes: "- [ ] Item A\n- [ ] Item B")
   let d2 = ItemDraft(transcript: "t", kind: .note, title: "Title", project: nil, due: nil, notes: "- [x] Item A\n- [ ] Item B")
   assert(d2.hasOnlyChecklistModifications(from: d1) == true)
   '
   ```

3. **Verify Full Xcode Integration Tests:**
   After implementation by the developer agent:
   ```bash
   xcodebuild test -scheme Musaidi -destination "platform=iOS Simulator,name=iPhone 16" -only-testing:MusaidiTests/PersistenceTests
   ```

### 5.2 Invalidation Conditions
- If `edit.preservingChecks` throws when `cleanup: false` on valid input, the merge fails and reverts to conflict rejection.
- If `session.candidate` is nil, `acceptContentEdit` returns `false` before reconciliation is reached.

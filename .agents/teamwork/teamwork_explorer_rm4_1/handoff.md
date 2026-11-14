# Handoff Report: R-06 Decouple `SavedItem` Audio Playback from `Capture` Table

## 1. Observation

1. **`Musaidi/Models/Models.swift:46-67`**:
   `SavedItem` is defined as:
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
   ```
   `SavedItem` has no `audioFilename` property, whereas `Capture` (line 26) defines `var audioFilename: String?`.

2. **`Musaidi/Services/AppStore.swift:582-585`**:
   `audioURL(id:)` is defined as:
   ```swift
   func audioURL(id: UUID) throws -> URL {
       guard let filename = try capture(id)?.audioFilename else { throw CocoaError(.fileNoSuchFile) }
       return try AudioFiles.url(for: filename)
   }
   ```
   Querying audio strictly queries `Capture` table by ID.

3. **`Musaidi/Services/AppStore.swift:390-402`**:
   In `prepare(id:draft:)`:
   ```swift
   if let item = try item(id) { item.apply(draft); item.isReady = false }
   else { context.insert(SavedItem(id: id, draft: draft, createdAt: capture.createdAt)) }
   ```
   `SavedItem` is instantiated without passing or setting `audioFilename`.

4. **`Musaidi/Services/AppStore.swift:451-475`**:
   In `deleteCapture(id:)`:
   ```swift
   func deleteCapture(id: UUID) {
       guard !isBusy else { return }
       do {
           guard let capture = try capture(id) else { return }
           capture.state = .deleting
           if let item = try item(id) { item.isReady = false }
           try persist()
           try finishDeletion(capture)
           if successID == id { successID = nil }
       } catch { errorMessage = error.localizedDescription }
   }
   ```
   If `capture(id)` is nil (e.g. after capture pruning), `deleteCapture` silently aborts at `guard let capture = try capture(id) else { return }`, failing to delete the `SavedItem`, failing to cancel the notification, and failing to delete the audio recording.
   Furthermore, in `finishDeletion` (lines 466-468):
   ```swift
   if try !captures().contains(where: { $0.id != capture.id && $0.audioFilename == capture.audioFilename }) {
       try AudioFiles.remove(capture.audioFilename)
   }
   ```
   Only `captures()` is checked for shared audio; `items()` is never checked, which leads to premature file deletion if split items share an audio file.

5. **Tool Commands and Results**:
   - `grep_search` confirmed UI call sites: `ItemDetailView.swift:329` and `ItemRow.swift:324` call `store.audioURL(id: item.id)`, and lines 107 and 235 call `store.deleteCapture(id: item.id)`.
   - `bash scripts/test_core.sh` ran 167 tests in 19 suites, passing in 0.462s with 0 failures.

---

## 2. Logic Chain

1. From Observation 1 and 2, when audio is played for a `SavedItem` in `ItemDetailView` or `ItemRow`, `AppStore.audioURL(id:)` fetches `capture(id)?.audioFilename`. If the `Capture` table record has been cleaned up or pruned, `capture(id)` evaluates to `nil`, throwing `CocoaError(.fileNoSuchFile)` and causing `hasAudio(id:)` to return `false`.
2. By adding `var audioFilename: String? = nil` to `SavedItem` (Observation 1), `SavedItem` acquires its own persistent reference to the recording file. Because it is an optional attribute (`String?`), SwiftData performs automatic lightweight schema migration on existing stores without schema migration plans.
3. From Observation 3, populating `item.audioFilename = capture.audioFilename` during `prepare(id:draft:)` and defensively in `finish(id:)` guarantees that any saved voice item carries its audio file pointer independently into `SavedItem`.
4. From Observation 2, changing `audioURL(id:)` to `guard let filename = try item(id)?.audioFilename ?? capture(id)?.audioFilename else { throw CocoaError(.fileNoSuchFile) }` ensures that committed items read directly from `item.audioFilename` (short-circuiting without hitting `Capture`), while uncommitted in-flight captures and unmigrated legacy items fall back to `capture.audioFilename`.
5. From Observation 4, redesigning `deleteCapture(id: UUID)` to locate `let capture = try capture(id)` and `let item = try item(id)`, and checking `guard capture != nil || item != nil else { return }`, allows deletion to proceed even if `capture` was pruned.
6. From Observation 4, checking both `allCaptures` and `allItems` for references to `filename` before calling `AudioFiles.remove(filename)` prevents premature file deletion for split items and prevents orphaned files when an item is deleted after its capture was pruned.

---

## 3. Caveats

- **External Capture Pruning Routine**: There is currently no automated cron or background function in the repository that prunes old `Capture` records; R-06 is designed as the architectural prerequisite that enables safe pruning without data loss.
- **Legacy Stores**: Items saved before this change will have `item.audioFilename == nil`. They will continue playing audio via the fallback `capture(id)?.audioFilename` as long as their historical `Capture` record is present.
- No other caveats.

---

## 4. Conclusion

Decoupling `SavedItem` audio playback from the `Capture` table is fully validated and ready for implementation.
1. `Musaidi/Models/Models.swift`: Add `var audioFilename: String? = nil` to `SavedItem` with updated `init(..., audioFilename: String? = nil)`.
2. `Musaidi/Services/AppStore.swift`:
   - In `audioURL(id:)`: use `try item(id)?.audioFilename ?? capture(id)?.audioFilename`.
   - In `prepare(id:draft:)`: set `item.audioFilename = capture.audioFilename`.
   - In `finish(id:)`: verify `if item.audioFilename == nil { item.audioFilename = capture.audioFilename }`.
   - In `deleteCapture(id:)` and `finishDeletion`: support deleting `SavedItem` when `Capture` is pruned, and enforce dual-table reference checks (`captures()` and `items()`) before removing audio files from disk.
3. `MusaidiTests/PersistenceTests.swift`: Add the 5 test cases designed in `analysis.md` Section 5.

---

## 5. Verification Method

1. **SPM Test Suite**:
   ```bash
   bash scripts/test_core.sh
   ```
   Expected: 167+ tests pass cleanly.
2. **Xcode Build & Test Suite**:
   ```bash
   python3 scripts/generate_project.py
   xcodebuild test -project Musaidi.xcodeproj -scheme Musaidi -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:MusaidiTests/AssistantWorkflowTests -only-testing:MusaidiTests/AssistantMigrationTests
   ```
   Or via physical device test / command-line tools.
3. **Inspect Implementation Files**:
   - Verify `Musaidi/Models/Models.swift:56-67` has `var audioFilename: String?` and default `nil` in `init`.
   - Verify `Musaidi/Services/AppStore.swift:390-402`, `451-475`, and `582-589` contain the updated logic.
4. **Invalidation Conditions**:
   - If `SavedItem.init` breaks existing callers without `audioFilename`.
   - If deleting one split item removes the shared audio file on disk while its twin remains.
   - If deleting a `SavedItem` whose `Capture` record is deleted leaves the audio file on disk or fails to cancel notifications.

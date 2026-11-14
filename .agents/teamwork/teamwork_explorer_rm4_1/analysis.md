# Deep-Dive Investigation Report: R-06 Decouple `SavedItem` Audio Playback from `Capture` Table

## 1. Executive Summary

- **Target Recommendation:** R-06 (`PROJECT_REVIEW.md:172-175`, `orchestrator_3/PROJECT.md:25`, `DISPATCH.md`).
- **Core Problem:** In the current implementation (`Musaidi/Services/AppStore.swift:582-589`), audio playback for a `SavedItem` delegates directly to querying the `Capture` table for a record with the same UUID (`capture(id)?.audioFilename`). Because `SavedItem` does not store `audioFilename`, pruning or cleaning up completed `Capture` records permanently destroys audio playback in the Library and Reminders views. Furthermore, `deleteCapture(id:)` aborts if the `Capture` record is missing, permanently trapping orphaned `SavedItem`s and preventing audio file cleanup.
- **Solution Strategy:**
  1. Add `var audioFilename: String? = nil` to `SavedItem` in `Musaidi/Models/Models.swift:46-67`.
  2. Update `AppStore.audioURL(id:)` to resolve via fallback: `item(id)?.audioFilename ?? capture(id)?.audioFilename`.
  3. Populate `item.audioFilename = capture.audioFilename` during save in `AppStore.prepare(id:draft:)` and defensively in `finish(id:)`.
  4. Redesign deletion in `AppStore.deleteCapture(id:)` and `finishDeletion` to handle cases where `Capture` has been pruned, ensuring notifications are cancelled, `SavedItem` is removed, and audio files on disk are cleaned up if and only if no other `Capture` or `SavedItem` references them.
  5. Expand unit tests in `MusaidiTests/PersistenceTests.swift` to verify persistence, capture pruning resilience, split-audio survival, deletion safety, and schema migration.

---

## 2. Detailed Problem Analysis & Observations

### 2.1 The Coupled Lifecycle Vulnerability
- In `Musaidi/Models/Models.swift`:
  - `Capture` (line 21) represents an ephemeral ingest/pipeline unit: recording, queueing, AI analysis, and user review. It holds `var audioFilename: String?` (line 26).
  - `SavedItem` (line 46) represents a durable user item: reminders, notes, and ideas. It holds text metadata (`transcript`, `title`, `project`, `due`, `notes`, `editData`), but **does NOT hold `audioFilename`**.
- In `Musaidi/Services/AppStore.swift:582-589`:
  ```swift
  func audioURL(id: UUID) throws -> URL {
      guard let filename = try capture(id)?.audioFilename else { throw CocoaError(.fileNoSuchFile) }
      return try AudioFiles.url(for: filename)
  }
  func hasAudio(id: UUID) -> Bool {
      guard let url = try? audioURL(id: id) else { return false }
      return FileManager.default.fileExists(atPath: url.path)
  }
  ```
  - `ItemDetailView` (line 329) and `ItemRow` (line 324) call `store.audioURL(id: item.id)` when the user plays audio.
  - They also check `store.hasAudio(id: item.id)` (lines 97 and 201) to decide whether to render the audio playback widget.
  - Because `audioURL(id:)` only checks `try capture(id)?.audioFilename`, any pruning of historical `Capture` records causes `hasAudio` to return `false` and `audioURL` to throw `.fileNoSuchFile`, rendering recorded audio inaccessible even though the audio file may still physically reside in `Recordings/`.

### 2.2 The Deletion Lock & File Leak Vulnerabilities
- In `Musaidi/Services/AppStore.swift:451-475`:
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

  private func finishDeletion(_ capture: Capture) throws {
      notifications.cancel(id: capture.id)
      if try !captures().contains(where: { $0.id != capture.id && $0.audioFilename == capture.audioFilename }) {
          try AudioFiles.remove(capture.audioFilename)
      }
      if let item = try item(capture.id) {
          try AudioFiles.remove(contentSession(item)?.audioFilename)
          context.delete(item)
      }
      context.delete(capture)
      try persist()
  }
  ```
  - **Bug 1 (Silent Deletion Abort):** When an item is displayed in `RemindersView` or `LibraryView`, its delete button invokes `store.deleteCapture(id: item.id)`. If `Capture` was pruned, `guard let capture = try capture(id) else { return }` silently returns! The `SavedItem` is NEVER deleted, notifications are never cancelled, and the audio file is orphaned.
  - **Bug 2 (Premature Audio Deletion for Split Items):** When an audio recording is split into multiple items (`analysis.items.count > 1`), both captures share `capture.audioFilename`. If Capture A is deleted while Item B exists (and Capture B was pruned or in a different state), line 466 only queries `captures()`. It fails to check `items()`, incorrectly concluding that no other entity uses the audio file, and deletes the audio file from disk (`try AudioFiles.remove(...)`), corrupting Item B's playback!
  - **Bug 3 (Audio Leak upon Pruned Item Deletion):** If an item is deleted after its capture was pruned, the audio file is never cleaned up from disk because line 467 is never reached.

---

## 3. Four Focus Areas: Investigation & Engineering Design

### 3.1 Focus Area 1: `Musaidi/Models/Models.swift`
#### Proposed Code Changes:
Add `var audioFilename: String? = nil` to `SavedItem`:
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
    var audioFilename: String?

    var kind: ItemKind { ItemKind(rawValue: kindRaw) ?? .note }
    var draft: ItemDraft {
        ItemDraft(transcript: transcript, kind: kind, title: title, project: project, due: due, notes: notes)
    }
    init(id: UUID, draft: ItemDraft, createdAt: Date = Date(), audioFilename: String? = nil) {
        self.id = id; self.createdAt = createdAt; self.transcript = draft.transcript
        self.kindRaw = draft.kind.rawValue; self.title = draft.title; self.project = draft.project
        self.due = draft.due; self.isReady = false; self.notes = draft.notes
        self.audioFilename = audioFilename
    }
    func apply(_ draft: ItemDraft) {
        transcript = draft.transcript; kindRaw = draft.kind.rawValue; title = draft.title
        project = draft.project; due = draft.due; notes = draft.notes
    }
```

#### SwiftData Schema Compatibility Analysis:
- Adding an optional property (`var audioFilename: String? = nil`) to a SwiftData `@Model` triggers automatic CoreData lightweight migration.
- Existing stores created under previous schemas will have SQLite column `ZAUDIOFILENAME` added with default value `NULL`.
- When decoded into Swift, `NULL` maps to `nil`.
- Providing `audioFilename: String? = nil` as an optional parameter with default `nil` in `init(id:draft:createdAt:audioFilename:)` preserves 100% source-code compatibility across all existing calls in tests and views (`SavedItem(id: id, draft: draft)`).

### 3.2 Focus Area 2: `Musaidi/Services/AppStore.swift`: `audioURL(id:)`
#### Proposed Code Changes:
Update `AppStore.audioURL(id:)` (`AppStore.swift:582-585`):
```swift
    func audioURL(id: UUID) throws -> URL {
        guard let filename = try item(id)?.audioFilename ?? capture(id)?.audioFilename else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try AudioFiles.url(for: filename)
    }
```
#### Evaluation & Invariants:
1. **Primary path (`item(id)?.audioFilename`):**
   - For any committed item with recorded audio, `item(id)?.audioFilename` returns immediately without fetching `Capture`.
   - Immune to historical `Capture` pruning.
2. **Fallback path (`capture(id)?.audioFilename`):**
   - For in-flight captures (in `.recording`, `.queued`, `.processing`, `.review`), `item(id)` returns `nil`, and the method smoothly falls back to `capture(id)?.audioFilename`.
   - For legacy items persisted prior to this migration (where `item.audioFilename == nil`), it falls back to `capture(id)?.audioFilename` if the capture still exists.
3. **Missing / No Audio:**
   - If neither record exists or neither has an `audioFilename` (e.g. typed notes or invalid UUIDs), throws `CocoaError(.fileNoSuchFile)`.
   - `hasAudio(id:)` calls `audioURL(id:)` inside `try?`, properly returning `false`.

### 3.3 Focus Area 3: Populating `item.audioFilename = capture.audioFilename` during Save
#### Locations in `Musaidi/Services/AppStore.swift`:
1. **`prepare(id:draft:)` (lines 390-396):**
   ```swift
   func prepare(id: UUID, draft: ItemDraft) throws {
       guard let capture = try capture(id), [.review, .committing, .saved].contains(capture.state) else { throw InputError.invalidFields }
       if let item = try item(id) {
           item.apply(draft)
           if item.audioFilename == nil { item.audioFilename = capture.audioFilename }
           item.isReady = false
       } else {
           context.insert(SavedItem(id: id, draft: draft, createdAt: capture.createdAt, audioFilename: capture.audioFilename))
       }
       capture.state = .committing; capture.message = nil
       try persist()
   }
   ```
2. **`finish(id:)` (lines 398-402):**
   Defensive assignment ensures that even if an item was previously prepared without `audioFilename`, the commit phase guarantees it is attached:
   ```swift
   func finish(id: UUID) throws {
       guard let item = try item(id), let capture = try capture(id) else { throw InputError.invalidFields }
       if item.audioFilename == nil { item.audioFilename = capture.audioFilename }
       item.isReady = true; capture.state = .saved; capture.message = nil
       try persist()
   }
   ```
3. **Split Captures (`applyAnalysis`, lines 510-517):**
   In `applyAnalysis`, when a multi-item voice note is analyzed, each child `Capture` is initialized with `audioFilename: capture.audioFilename`.
   When the user saves each item, `prepare` assigns that `audioFilename` to the respective `SavedItem`. Both items correctly and safely reference the shared audio file.

### 3.4 Focus Area 4: Deletion Safety & Disk Cleanup
#### Redesigned `deleteCapture(id:)` and `finishDeletion`:
```swift
    // Callers must present a confirmation dialog, including Undo.
    func deleteCapture(id: UUID) {
        guard !isBusy else { return }
        do {
            let capture = try capture(id)
            let item = try item(id)
            guard capture != nil || item != nil else { return }

            capture?.state = .deleting
            item?.isReady = false
            try persist()

            try finishDeletion(id: id, capture: capture, item: item)
            if successID == id { successID = nil }
        } catch { errorMessage = error.localizedDescription }
    }

    private func finishDeletion(_ capture: Capture) throws {
        try finishDeletion(id: capture.id, capture: capture, item: try item(capture.id))
    }

    private func finishDeletion(id: UUID, capture: Capture?, item: SavedItem?) throws {
        // Persist the user's confirmed intent first, so a crash cannot resurrect a deleted reminder.
        notifications.cancel(id: id)
        if playback.isPlaying(id: id) {
            playback.stop()
        }

        let filenamesToClean = Set([capture?.audioFilename, item?.audioFilename].compactMap { $0 })
        let allCaptures = try captures()
        let allItems = try items()

        for filename in filenamesToClean {
            let hasOtherCapture = allCaptures.contains { $0.id != id && $0.audioFilename == filename }
            let hasOtherItem = allItems.contains { $0.id != id && $0.audioFilename == filename }

            if !hasOtherCapture && !hasOtherItem {
                try AudioFiles.remove(filename)
            }
        }

        if let item {
            try AudioFiles.remove(contentSession(item)?.audioFilename)
            context.delete(item)
        }
        if let capture {
            context.delete(capture)
        }
        try persist()
    }
```

#### Deletion Safety Invariants:
1. **Pruned Capture Resilience:** If `capture == nil` and `item != nil`, deletion proceeds cleanly: notification is cancelled, audio is cleaned up (if unshared), and `item` is deleted from SwiftData context.
2. **Uncommitted Capture Resilience:** If `item == nil` and `capture != nil`, deletion proceeds cleanly: pending recording/review capture and audio file are deleted.
3. **Shared Audio Reference Counting:** If `filename` is shared across split items (either multiple `Capture`s or multiple `SavedItem`s), the file is removed from disk **only when the last referencing entity is deleted**.
4. **Crash Interruption Recovery:** `activate()` (lines 183-185) executes `for capture in try captures() where capture.state == .deleting { try finishDeletion(capture) }`. Using the backward-compatible overload `finishDeletion(_ capture: Capture)` guarantees clean recovery after an interrupted deletion.

---

## 4. Proposed Code Snippets (Diffs)

### 4.1 `Musaidi/Models/Models.swift`
```diff
--- a/Musaidi/Models/Models.swift
+++ b/Musaidi/Models/Models.swift
@@ -56,6 +56,7 @@ final class SavedItem {
     var isReady: Bool
     var notes: String?
     var editData: Data?
+    var audioFilename: String?
 
     var kind: ItemKind { ItemKind(rawValue: kindRaw) ?? .note }
     var draft: ItemDraft {
         ItemDraft(transcript: transcript, kind: kind, title: title, project: project, due: due, notes: notes)
     }
-    init(id: UUID, draft: ItemDraft, createdAt: Date = Date()) {
+    init(id: UUID, draft: ItemDraft, createdAt: Date = Date(), audioFilename: String? = nil) {
         self.id = id; self.createdAt = createdAt; self.transcript = draft.transcript
         self.kindRaw = draft.kind.rawValue; self.title = draft.title; self.project = draft.project
         self.due = draft.due; self.isReady = false; self.notes = draft.notes
+        self.audioFilename = audioFilename
     }
```

### 4.2 `Musaidi/Services/AppStore.swift`
```diff
--- a/Musaidi/Services/AppStore.swift
+++ b/Musaidi/Services/AppStore.swift
@@ -390,7 +390,11 @@ extension AppStore: ItemRepository {
     func prepare(id: UUID, draft: ItemDraft) throws {
         guard let capture = try capture(id), [.review, .committing, .saved].contains(capture.state) else { throw InputError.invalidFields }
-        if let item = try item(id) { item.apply(draft); item.isReady = false }
-        else { context.insert(SavedItem(id: id, draft: draft, createdAt: capture.createdAt)) }
+        if let item = try item(id) {
+            item.apply(draft)
+            if item.audioFilename == nil { item.audioFilename = capture.audioFilename }
+            item.isReady = false
+        } else {
+            context.insert(SavedItem(id: id, draft: draft, createdAt: capture.createdAt, audioFilename: capture.audioFilename))
+        }
         capture.state = .committing; capture.message = nil
         try persist()
     }
 
     func finish(id: UUID) throws {
         guard let item = try item(id), let capture = try capture(id) else { throw InputError.invalidFields }
+        if item.audioFilename == nil { item.audioFilename = capture.audioFilename }
         item.isReady = true; capture.state = .saved; capture.message = nil
         try persist()
     }
@@ -451,20 +455,36 @@ extension AppStore {
     func deleteCapture(id: UUID) {
         guard !isBusy else { return }
         do {
-            guard let capture = try capture(id) else { return }
-            capture.state = .deleting
-            if let item = try item(id) { item.isReady = false }
+            let capture = try capture(id)
+            let item = try item(id)
+            guard capture != nil || item != nil else { return }
+            capture?.state = .deleting
+            item?.isReady = false
             try persist()
-            try finishDeletion(capture)
+            try finishDeletion(id: id, capture: capture, item: item)
             if successID == id { successID = nil }
         } catch { errorMessage = error.localizedDescription }
     }
 
     private func finishDeletion(_ capture: Capture) throws {
-        notifications.cancel(id: capture.id)
-        if try !captures().contains(where: { $0.id != capture.id && $0.audioFilename == capture.audioFilename }) {
-            try AudioFiles.remove(capture.audioFilename)
+        try finishDeletion(id: capture.id, capture: capture, item: try item(capture.id))
+    }
+
+    private func finishDeletion(id: UUID, capture: Capture?, item: SavedItem?) throws {
+        notifications.cancel(id: id)
+        if playback.isPlaying(id: id) { playback.stop() }
+        let filenamesToClean = Set([capture?.audioFilename, item?.audioFilename].compactMap { $0 })
+        let allCaptures = try captures()
+        let allItems = try items()
+        for filename in filenamesToClean {
+            let hasOtherCapture = allCaptures.contains { $0.id != id && $0.audioFilename == filename }
+            let hasOtherItem = allItems.contains { $0.id != id && $0.audioFilename == filename }
+            if !hasOtherCapture && !hasOtherItem {
+                try AudioFiles.remove(filename)
+            }
         }
         if let item {
             try AudioFiles.remove(contentSession(item)?.audioFilename)
             context.delete(item)
         }
         if let capture {
             context.delete(capture)
         }
         try persist()
     }
@@ -582,7 +602,9 @@ extension AppStore {
     func audioURL(id: UUID) throws -> URL {
-        guard let filename = try capture(id)?.audioFilename else { throw CocoaError(.fileNoSuchFile) }
+        guard let filename = try item(id)?.audioFilename ?? capture(id)?.audioFilename else {
+            throw CocoaError(.fileNoSuchFile)
+        }
         return try AudioFiles.url(for: filename)
     }
     func hasAudio(id: UUID) -> Bool {
```

---

## 5. Test Design & Verification Suite

The following 5 unit test cases should be added to `MusaidiTests/PersistenceTests.swift`:

1. `savedItemPlaysAudioAfterCaptureIsPruned()`
   - Save an item with an audio recording file.
   - Assert `item.audioFilename == filename`.
   - Prune (delete) the `Capture` record from SwiftData context.
   - Assert `store.capture(id) == nil` and `store.item(id) != nil`.
   - Assert `store.hasAudio(id: id) == true`.
   - Assert `try store.audioURL(id: id)` returns the exact file URL and file exists on disk.

2. `deletingSavedItemRemovesAudioWhenCaptureIsPruned()`
   - Save an item with an audio recording file.
   - Delete/prune the `Capture` record.
   - Invoke `store.deleteCapture(id: id)`.
   - Assert `store.item(id) == nil`.
   - Assert `FileManager.default.fileExists(atPath: fileURL.path) == false`.
   - Assert notification is cancelled.

3. `sharedAudioBetweenSplitItemsSurvivesUntilAllDeleted()`
   - Create two `Capture` objects sharing one `filename`.
   - Save both into `SavedItem`s.
   - Delete/prune both `Capture` objects.
   - Delete the first `SavedItem`.
   - Assert the second item still has audio (`store.hasAudio(id: id2) == true`) and file exists on disk.
   - Delete the second `SavedItem`.
   - Assert audio file is deleted from disk.

4. `legacySavedItemWithoutAudioFilenameFallsBackToCapture()`
   - Insert a legacy `SavedItem` where `audioFilename == nil`.
   - Insert a matching `Capture` with `audioFilename = filename`.
   - Assert `store.hasAudio(id: id) == true`.
   - Assert `store.audioURL(id: id)` falls back to the capture's audio file.

5. `assistantMigrationTestsVerifyNilAudioFilename()`
   - In `AssistantMigrationTests`: verify an item loaded from `PreviousAssistantSchema` has `item.audioFilename == nil` and does not crash.

---

## 6. Resource & Environmental Considerations (Apple M1 8GB RAM)
- No additional background threads or long-lived tasks are introduced.
- Fetch descriptors use `#Predicate { $0.id == id }` with `fetchLimit = 1`.
- Audio reference counting queries execute against in-memory contexts or local SQLite stores and run in sub-millisecond time.
- All testing commands (`swift test`, `xcodebuild`) can be run sequentially without simulator overhead.

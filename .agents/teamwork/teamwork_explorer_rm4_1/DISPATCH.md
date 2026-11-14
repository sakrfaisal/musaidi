# Dispatch: Explorer 1 for Milestone 4 (R-06: SavedItem Audio Decoupling)

## Objective
Investigate R-06: Decouple `SavedItem` audio playback from the `Capture` table in `Musaidi/Models/Models.swift` and `Musaidi/Services/AppStore.swift`.

## Focus Areas
1. `Musaidi/Models/Models.swift:46-67`:
   - Inspect `SavedItem` SwiftData model.
   - Propose adding `var audioFilename: String? = nil` to `SavedItem`.
   - Verify SwiftData schema compatibility with existing stores (optional attribute).
2. `Musaidi/Services/AppStore.swift`:
   - Inspect `audioURL(id:)` (lines 501-504 or equivalent): currently searches `Capture` table.
   - Propose fallback: `item(id)?.audioFilename ?? capture(id)?.audioFilename`.
   - Inspect where items are saved from captures (e.g., `processQueue()`, `save()`, `SavePipeline`) and ensure `item.audioFilename = capture.audioFilename` is set.
   - Inspect item deletion: ensure audio files are cleanly deleted when `SavedItem` is deleted, regardless of whether `Capture` still exists.
3. Design unit and persistence tests in `MusaidiTests/PersistenceTests.swift`.

## Inputs
- Scope Document: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_3/PROJECT.md`
- Master Plan: `/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md`
- Original Request: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md`

## Constraints
- Read-only investigation — DO NOT modify source code or run heavy commands directly.
- Apple M1 8GB RAM: Keep resource use modest.
- Write your full analysis and handoff report in your working directory.


## 2026-11-08T00:06:24Z
From: c3f04717-22f1-4c4a-8fef-aee1600666ef
Message:
Investigate R-06: Decouple `SavedItem` audio playback from the `Capture` table.
Analyze:
1. `Musaidi/Models/Models.swift`: adding `var audioFilename: String? = nil` to `SavedItem` SwiftData model.
2. `Musaidi/Services/AppStore.swift`: updating `audioURL(id:)` to check `item(id)?.audioFilename ?? capture(id)?.audioFilename`.
3. Populating `item.audioFilename = capture.audioFilename` during save in `AppStore.swift`.
4. Deletion safety: ensuring deleting an item deletes its recording file even if the `Capture` record is pruned.

Constraints:
- READ-ONLY investigation: do NOT modify any source code files.
- Keep CPU and memory usage modest (Apple M1 8GB RAM).
- Write your findings to `analysis.md` and `handoff.md` in your working directory.
- Report back when done with send_message.

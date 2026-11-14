# Dispatch: Replacement Worker for Milestone 4 (R-06, R-15, R-16)

## 2026-11-08T08:33:29Z
The previous worker encountered a stall/timeout. You are the fresh replacement worker for Milestone 4 (R-06, R-15, R-16).
Branch: `feature/musaidi-roadmap-improvements` (current verified commit is `f20ecf5`).

## Objective
Implement Milestone 4 of the Musaidi transformation roadmap:
1. **R-06 (SavedItem Audio Decoupling)**:
   - In `Musaidi/Models/Models.swift`: Add `var audioFilename: String? = nil` to `SavedItem` and update `init` with default `audioFilename: String? = nil`.
   - In `Musaidi/Services/AppStore.swift`:
     - In `audioURL(id:)`: use `try item(id)?.audioFilename ?? capture(id)?.audioFilename`.
     - In `prepare(id:draft:)` and `finish(id:)`: assign `item.audioFilename = capture.audioFilename`.
     - In `deleteCapture(id:)` and `finishDeletion`: allow deleting when `Capture` record is pruned, and check both `captures()` and `items()` before removing audio files from disk.
   - Add unit tests in `MusaidiTests/PersistenceTests.swift`.

2. **R-15 (Interactive Notifications & Auto-Pruning)**:
   - In `Musaidi/Services/NotificationService.swift`:
     - Clean up expired alerts: invoke `center.removeAllDeliveredNotifications()` in `schedule` and `reconcile`.
     - Register `UNNotificationCategory` (`MusaidiReminderCategory`) with actions for "إتمام" (`COMPLETE_ACTION`) and "تأجيل ساعة" (`SNOOZE_ACTION`).
     - Set `content.categoryIdentifier = "MusaidiReminderCategory"`.
     - Implement `UNUserNotificationCenterDelegate` methods handling complete, snooze (+1h), and deep-link actions in coordination with `AppStore`.
   - Add unit tests for notification actions and auto-pruning.

3. **R-16 (Resilient Checklist Reconciliation in `acceptContentEdit`)**:
   - In `Sources/MusaidiCore/Proposal.swift` / `MarkdownBlock.swift`: add helper `hasOnlyChecklistModifications(from:)`.
   - In `Musaidi/Services/AppStore.swift:673-678` (`acceptContentEdit`):
     - Replace strict equality check with resilient reconciliation: if core fields match and only checklist checkmark states differ, call `edit.preservingChecks(from: item.notes ?? item.displayNotes ?? item.transcript, cleanup: false)` to merge active check states into the candidate.
   - Add unit tests in `Tests/MusaidiCoreTests/` and `MusaidiTests/`.

## Explorer Handoff Reports to Read
1. Explorer 1 (R-06): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm4_1/handoff.md` (and `analysis.md`)
2. Explorer 2 (R-15): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm4_2/handoff.md` (and `analysis.md`)
3. Explorer 3 (R-16): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm4_3/handoff.md` (and `analysis.md` and `proposed_changes.patch`)

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Constraints & Environment
- Host machine: Apple M1 with 8 GB RAM. Keep CPU/memory modest.
- Xcode commands prefix: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`
- Sequential execution: `-jobs 1 -parallel-testing-enabled NO`
- Single simulator discipline: inspect booted simulators, boot max 1, shut down immediately after tests.
- Branch: `feature/musaidi-roadmap-improvements`
- Verification:
  - `bash scripts/test_core.sh`
  - Simulator tests with `-jobs 1` (then immediately shut down simulator)
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/build_ipa.sh`
- Commit your changes with a clear conventional commit message when verified:
  `git commit -am "feat(m4): decouple SavedItem audio, add interactive notifications, and resilient checklist reconciliation"`

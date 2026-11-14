## 2026-11-08T00:15:09Z

You are teamwork_worker (Worker for Milestone 4).
Your working directory is: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_rm4/
Your parent conversation ID is: c3f04717-22f1-4c4a-8fef-aee1600666ef

MANDATORY: Read the Original User Request before starting work:
Path: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Also read:
- Scope Document: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_3/PROJECT.md
- Master Plan: /Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md
- Your dispatch instructions: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_rm4/DISPATCH.md
- Explorer 1 Handoff (R-06): /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm4_1/handoff.md
- Explorer 2 Handoff (R-15): /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm4_2/handoff.md
- Explorer 3 Handoff (R-16): /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm4_3/handoff.md

Your Tasks:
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

4. **Verification**:
   - `bash scripts/test_core.sh`
   - Xcodebuild test sequential: `-jobs 1 -parallel-testing-enabled NO`.
   - Shut down simulator immediately after tests (`xcrun simctl shutdown all`), verify 0 booted simulators left.
   - Verify release IPA: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/build_ipa.sh`.
   - Commit changes to `feature/musaidi-roadmap-improvements` with a clear message:
     `git commit -am "feat(m4): decouple SavedItem audio, add interactive notifications, and resilient checklist reconciliation"`

Constraints:
- Apple M1 8GB RAM: Keep CPU/memory modest, `-jobs 1`.
- Clean commit on `feature/musaidi-roadmap-improvements`.
- Write handoff report in your working directory and notify with `send_message`.

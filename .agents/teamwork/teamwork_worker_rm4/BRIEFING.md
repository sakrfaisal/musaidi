# BRIEFING — 2026-11-08T00:15:30Z

## Mission
Implement Milestone 4: R-06 (SavedItem Audio Decoupling), R-15 (Interactive Notifications & Auto-Pruning), and R-16 (Resilient Checklist Reconciliation in acceptContentEdit).

## 🔒 My Identity
- Archetype: teamwork_worker
- Roles: implementer, qa, specialist
- Working directory: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_rm4/
- Original parent: c3f04717-22f1-4c4a-8fef-aee1600666ef
- Milestone: Milestone 4 (R-06, R-15, R-16)

## 🔒 Key Constraints
- Apple M1 with 8 GB RAM: Keep CPU and memory modest.
- Xcodebuild test sequential: `-jobs 1 -parallel-testing-enabled NO`.
- Never run more than one simulator at a time. Shut down all simulators immediately after test run (`xcrun simctl shutdown all`) and verify 0 booted simulators.
- Avoid concurrent heavyweight validation jobs.
- Clean commit on `feature/musaidi-roadmap-improvements`.
- Integrity Mandate: genuine implementation, no dummy facades, no hardcoded test shortcuts.

## Current Parent
- Conversation ID: c3f04717-22f1-4c4a-8fef-aee1600666ef
- Updated: not yet

## Task Summary
- **What to build**:
  1. R-06: Decouple SavedItem audio filename from Capture lifecycle. Persist audioFilename on SavedItem; handle disk cleanup only when both Capture and SavedItem no longer reference the audio.
  2. R-15: Interactive notifications with categories ("MusaidiReminderCategory"), action handlers for Complete ("إتمام") and Snooze ("تأجيل ساعة"), and automatic pruning of delivered notifications.
  3. R-16: Resilient checklist reconciliation in `acceptContentEdit`: detect checklist-only differences and preserve active checkmarks.
- **Success criteria**:
  - All unit tests pass in `test_core.sh` and `xcodebuild test`.
  - IPA builds cleanly.
  - No simulator left running.
- **Interface contracts**: PROJECT_REVIEW.md, PROJECT.md
- **Code layout**: Sources/MusaidiCore, Musaidi/, MusaidiTests/, Tests/MusaidiCoreTests/

## Key Decisions Made
- [TBD]

## Change Tracker
- **Files modified**: None yet
- **Build status**: Untested
- **Pending issues**: None

## Quality Status
- **Build/test result**: Untested
- **Lint status**: Clean
- **Tests added/modified**: TBD

## Loaded Skills
- None requested in dispatch

## Artifact Index
- DISPATCH.md — assignment details
- progress.md — liveness heartbeat

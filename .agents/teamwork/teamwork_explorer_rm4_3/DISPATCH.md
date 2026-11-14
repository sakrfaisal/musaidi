# Dispatch: Explorer 3 for Milestone 4 (R-16: Resilient Checklist Reconciliation)

## Objective
Investigate R-16: Implement resilient checklist reconciliation in `acceptContentEdit` in `Musaidi/Services/AppStore.swift:591-596`.

## Focus Areas
1. `Musaidi/Services/AppStore.swift:591-596`:
   - Inspect current `acceptContentEdit`:
     ```swift
     guard item.draft == session.baseline else {
         throw AppError.concurrentEdit
     }
     ```
   - Analyze why this fails if the user checks off a checklist item (`- [ ] ` -> `- [x] `) while the voice edit session is in flight.
2. Three-way merge & check preservation:
   - Inspect `preservingChecks(from:cleanup:)` in `MarkdownBlock` / `Proposal.swift` / `Sources/MusaidiCore/`.
   - Design logic in `acceptContentEdit` that checks if the difference between `item.draft` and `session.baseline` is ONLY checklist checkmark state changes.
   - If only checks changed, merge active check states from `item.notes ?? item.transcript` into `session.candidate` using `preservingChecks`.
   - If other content fields changed (e.g. title, due date, kind), preserve standard concurrency conflict handling.
3. Design unit and integration tests in `MusaidiTests/`.

## Inputs
- Scope Document: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_3/PROJECT.md`
- Master Plan: `/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md`
- Original Request: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md`

## Constraints
- Read-only investigation — DO NOT modify source code or run heavy commands directly.
- Apple M1 8GB RAM: Keep resource use modest.
- Write your full analysis and handoff report in your working directory.

## 2026-11-08T00:06:40Z
Received dispatch message:
Assignment:
Investigate R-16: Resilient checklist reconciliation in `acceptContentEdit`.
Analyze:
1. `Musaidi/Services/AppStore.swift:591-596`: current strict equality guard (`guard item.draft == session.baseline else { throw AppError.concurrentEdit }`).
2. Why this causes friction when a user checks off items (`- [ ] ` -> `- [x] `) while the voice edit session is in flight.
3. How to check if ONLY checklist checkmark states differ between `item.draft` and `session.baseline`.
4. How to use `preservingChecks(from:cleanup:)` to cleanly merge checkmark states into `session.candidate` while maintaining conflict safety for other draft fields.

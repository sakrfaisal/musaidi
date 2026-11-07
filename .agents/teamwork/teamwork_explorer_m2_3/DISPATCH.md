## 2026-11-07T21:30:00Z

# Explorer 3 Dispatch: Milestone 2 — Background Task Lifecycle (R-07)

## Identity & Assignment
- Working directory: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m2_3`
- Role: App Lifecycle & Background Task Explorer (`teamwork_explorer`)
- Scope: R-07 (Protect in-flight proposal processing with `UIBackgroundTaskIdentifier`)
- Target files to investigate:
  - `Musaidi/Services/AppStore.swift:104-125, 230-310` (`processQueue` and background task handling)
  - `Musaidi/App/MusaidiApp.swift` (scene phase changes, background triggers)
  - `MusaidiTests/PersistenceTests.swift`

## Mandatory Documents to Read First
- ORIGINAL_REQUEST path: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md`
- Master Plan: `/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md` (§1 Application logic and business workflows, R-07)
- Project Scope: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_2/PROJECT.md`

## Investigation Questions & Tasks
1. **R-07 (Background Task Protection):**
   - Inspect `AppStore.swift:104-125` and the `processQueue()` method.
   - What happens when a user records voice in Musaidi and immediately locks their iPhone or swipes to another app before Gemini returns the structured JSON proposal?
   - Without a background task identifier, iOS suspends the app process within ~2-3 seconds, potentially dropping the network request or leaving the capture in an unfinished `.recorded` state until next app launch.
   - How should `UIApplication.shared.beginBackgroundTask(withName: "Musaidi.ProcessQueue")` be wrapped around the processing queue loop?
   - How should `expirationHandler` be handled cleanly? (e.g., mark queue as suspended/interrupted, safely end background task identifier).
   - What happens in pure test environments where `UIApplication.shared` might not be initialized or might require checking `UIApplication.shared` or guarding against background execution?
   - Design a clean, decoupled abstraction or protocol/closure (e.g. `backgroundTaskProvider` or `BackgroundActivityManager`) so that `AppStore` can run seamlessly in both iOS app runtime and headless simulator/XCTest suites.
2. Provide concrete code diffs with exact line numbers and unit tests.

Do NOT modify implementation code directly. Write your complete analysis and findings in `handoff.md` and send a message when done.

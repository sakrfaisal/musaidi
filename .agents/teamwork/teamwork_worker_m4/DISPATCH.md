## 2026-11-01T14:13:23Z
You are the Milestone 4 Implementation Worker for Musaidi (مساعدي) native iOS AI voice assistant.

## Working Directory
`/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_m4/`

## Mandatory Documents to Read First
1. `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md` (Read first verbatim)
2. `/Users/sakhr/projects/ai_voice_assistant/PROJECT.md`
3. `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m4_1/exploration_report.md` (Feature 13 blueprints)
4. `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m4_2/exploration_report.md` (Feature 14 blueprints)
5. `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m4_3/exploration_report.md` (Features 15, 16, 17 blueprints)

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Local Machine Constraints (Apple M1, 8 GB RAM)
- Keep CPU and memory use modest.
- Run builds and tests sequentially (`-jobs 1`).
- Never run more than one simulator at a time. Before running any simulator checks, verify booted devices with `xcrun simctl list devices booted`. Shut down any simulator started for your checks (`xcrun simctl shutdown <device>` / quit Simulator.app) so 0 booted devices remain.
- Set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` for all `swift` and `xcodebuild` invocations.

## Scope of Implementation
1. **Feature 13: Saved Audio Playback & Multi-Speed Control**:
   - `Musaidi/Services/AudioFiles.swift`:
     - Add `filename(for id: UUID) -> String`
     - Add `url(for id: UUID) throws -> URL`
     - Add `exists(id: UUID) -> Bool`
     - Define `PlaybackRate: Float, CaseIterable, Identifiable, CustomStringConvertible` (1.0, 1.25, 1.5, 2.0).
     - Relocate and enhance `AudioPlaybackCoordinator` from `PendingRow.swift` to `AudioFiles.swift`. Add variable playback rate support (`player.enableRate = true; player.rate = selectedRate.rawValue`), speed cycling, speed setting, and proper state cleanup.
   - `Musaidi/Views/PendingRow.swift`:
     - Remove inline `AudioPlaybackCoordinator` declaration (lines 118-156). Retain usage of `store.playback`.
   - `Musaidi/Views/ItemRow.swift`:
     - In items with saved audio (`AudioFiles.exists(id: item.id)`), add audio playback controls (Play/Stop button, speed selector menu/cycle, VoiceOver label, haptics).
   - Add unit tests in `Tests/MusaidiCoreTests` or `MusaidiTests`.

2. **Feature 14: Assistant Persona & Style Customization**:
   - `Sources/MusaidiCore/AssistantPersona.swift`:
     - Define `AssistantPersona: String, CaseIterable, Codable, Sendable, Identifiable` (`.concise`, `.balanced`, `.detailed`).
     - Arabic title, Arabic description, and `promptInstruction: String`.
     - Static `storageKey = "assistantPersona"`.
   - `Sources/MusaidiCore/GeminiClient.swift`:
     - Add `persona: AssistantPersona = .balanced` parameter to `propose` and `makeRequest`.
     - In `systemInstruction`, append `\n\nأسلوب صياغة المساعد: \(persona.promptInstruction)`.
     - CRITICAL: Preserve 100% of the 7-field JSON schema, RFC 3339 timestamps, single-item boundary, and anti-injection instructions.
   - `Musaidi/Services/AppStore.swift`:
     - Expose `persona: AssistantPersona` property.
     - Add overloaded initializer for backward compatibility with 3-arg closures in existing tests.
     - In `processQueue()`, pass `self.persona` to `proposalProvider`.
   - `Musaidi/Views/SettingsView.swift`:
     - Add "شخصية وأسلوب المساعد" section with `@AppStorage(AssistantPersona.storageKey)`.
     - Accessible list with 44pt touch targets, selection checkmarks, `Haptics.playSelection()`, and combined VoiceOver labels.
   - Add unit tests in `Tests/MusaidiCoreTests/AssistantPersonaTests.swift`.

3. **Feature 15: Quick Voice Action / Prompt Chips**:
   - `Musaidi/Views/HomeView.swift`:
     - Add `QuickPromptChipsView` with chips ("تذكير جديد", "فكرة سريعة", "ملاحظة").
     - Tapping a chip pre-fills text with prefix (`"ذكّرني "`, `"فكرة: "`, `"ملاحظة: "`), focuses keyboard (`typing = true`), plays `Haptics.playSelection()`, and highlights the active chip.
     - Horizontal scrolling with 44pt minimum touch targets.

4. **Feature 16: Item Share & Markdown Export**:
   - `Musaidi/Models/Models.swift` (or dedicated extension):
     - Add `formattedMarkdown` property to `SavedItem` and `ItemDraft` using `Theme.locale` (`ar_SA@numbers=latn`).
   - `Musaidi/Views/ItemRow.swift`:
     - Add native SwiftUI `ShareLink` inside `actionLayout` with >= 44pt touch target.
   - `Musaidi/Views/ItemEditor.swift`:
     - Add `ShareLink` in `ToolbarItem(placement: .topBarTrailing)`.

5. **Feature 17: Today's Productivity Highlights Card**:
   - `Musaidi/Views/HomeView.swift`:
     - Add `TodayProductivityHighlightsCard` displaying today's due count, completed count, overdue items alert, and next upcoming reminder.
     - CRITICAL 30Hz METERING ISOLATION: The card and its metrics calculation MUST NOT reference `AudioRecorder.audioLevel` or `elapsed`. Aggregate in-memory over `[SavedItem]` to avoid iOS 17 SwiftData `#Predicate` crashes.

6. **Project & Test Updates**:
   - Run `python3 scripts/generate_project.py` to register all new files in `Musaidi.xcodeproj`.
   - Run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` to verify all Core tests pass.
   - Run iOS build commands sequentially.
   - Ensure 0 booted simulators at the end.

## Deliverables
- Keep `progress.md` updated with liveness timestamps.
- Write `handoff.md` with:
  1. Observation (what was changed and verified)
  2. Logic Chain (architectural rationale)
  3. Caveats (any limitations or assumptions)
  4. Conclusion (summary of implemented features)
  5. Verification Method (exact commands run and output)
- Send completion message to parent upon finishing.

## 2026-11-08T09:43:02Z

You are teamwork_worker_rm5, an implementation worker agent.
Your working directory is: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_rm5/`

MANDATORY FIRST STEP:
Read `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md` before starting work. Do not skip this.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

State & Reference Documents:
- `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_4/PROJECT.md`
- `/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md`
- Explorer 1 Handoff (R-09 HomeView Decomposition): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm5_1/handoff.md`
- Explorer 2 Handoff (R-10 View Deduplication): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm5_2/handoff.md`
- Explorer 3 Handoff (R-17 Onboarding Sheet & Priming): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm5_3/handoff.md`

Host & Machine Constraints (Non-negotiable per AGENTS.md):
- The machine is an Apple M1 with 8 GB RAM. Keep CPU and memory usage modest.
- All testing on simulator MUST be strictly sequential (`-jobs 1 -parallel-testing-enabled NO`).
- Never run more than one simulator at a time.
- After running tests, immediately shut down all booted simulators (`xcrun simctl shutdown all`).

Objective:
Implement Milestone 5 (Presentation Modularity & Onboarding: R-09, R-10, R-17) on branch `feature/musaidi-roadmap-improvements`.

Tasks to Implement:

1. R-09: Decompose `Musaidi/Views/HomeView.swift`
   - Create directory `Musaidi/Views/Components/` if it does not already exist.
   - Implement `Musaidi/Views/Components/WaveformVisualizer.swift`:
     - Contains `AudioWaveformVisualizer` and `HeroBreathingHalo`.
     - Observes `@Environment(\.accessibilityReduceMotion)`.
     - Preserves dual initializers (observing recorder vs explicit test levels).
   - Implement `Musaidi/Views/Components/QuickPromptChipsView.swift`:
     - Contains `QuickPromptChip` and `QuickPromptChipsView`.
     - Handles prefix manipulation, haptics (`Haptics.playSelection()`), and focus state.
   - Implement `Musaidi/Views/Components/TodayProductivityHighlightsCard.swift`:
     - Contains `ProductivitySummary` and `TodayProductivityHighlightsCard`.
     - `ProductivitySummary` MUST keep its exact initializer: `init(items: [SavedItem], now: Date = Date(), calendar: Calendar = .current)` and fields (`dueCount`, `completedCount`, `overdueCount`, `nextReminder`) to remain 100% compatible with `MusaidiTests/ProductivitySummaryTests.swift`.
   - Refactor `Musaidi/Views/HomeView.swift` to remove the extracted types and cleanly assemble them.

2. R-10: Consolidate Duplicated Project Filter Chips and Custom Snooze Views
   - Implement `Musaidi/Views/Components/ProjectFilterBar.swift`:
     - Accepts `projects: [Project]`, `selectedProject: Binding<String?>`, optional `onSelect: ((String?) -> Void)?`.
     - Handles "كل المشاريع", "بدون مشروع", and project names with `.listRowInsets`, `.listRowBackground(Color.clear)`, `.listRowSeparator(.hidden)`.
     - Enhances VoiceOver accessibility with `.isSelected` traits and Arabic hints.
   - Implement `Musaidi/Views/Components/CustomSnoozeSheet.swift`:
     - Accepts `item: SavedItem` and optional `onSnooze: ((Date) async -> Void)?`.
     - Default snooze date: `max(item.due ?? Date(), Date()).addingTimeInterval(3600)`.
     - Form layout with Arabic DatePicker, "تأجيل التذكير" button, and proper async save handling.
   - Refactor call sites:
     - `Musaidi/Views/RemindersView.swift`: replace duplicated `projectFilterSection` with `ProjectFilterBar`, and `snoozeSheet` with `CustomSnoozeSheet`. Remove unused state variables.
     - `Musaidi/Views/LibraryView.swift`: replace duplicated `projectFilterSection` with `ProjectFilterBar`.
     - `Musaidi/Views/ItemRow.swift`: replace duplicated custom snooze sheet with `CustomSnoozeSheet`. Remove unused state variables.
   - Add unit tests in `MusaidiTests/ComponentDeduplicationTests.swift` validating `ProjectFilterBar` and `CustomSnoozeSheet` instantiation, layout, and accessibility.

3. R-17: First-Launch Onboarding Sheet & Permission Priming
   - Implement `Musaidi/Views/OnboardingView.swift`:
     - Beautiful Arabic-first welcome, value proposition, and 4 feature highlights with custom SF Symbols.
     - Permission priming: education BEFORE system alerts for microphone (`AVAudioApplication.requestRecordPermission`) and notifications (`UNUserNotificationCenter.requestAuthorization`).
     - Real-time status feedback (.notDetermined -> action button, .granted -> green "مُفعّل" badge, .denied -> "فتح الإعدادات" button) with automatic refresh on `scenePhase == .active`.
     - Non-blocking "ابدأ استخدام مساعدي" CTA with `Haptics.playSuccess()`, VoiceOver announcement, and `@AppStorage("hasCompletedOnboarding")`.
   - Refactor `Musaidi/Views/RootView.swift`:
     - Wire `@AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false`.
     - Present `.sheet(isPresented: $showingOnboarding)` on first launch with `.interactiveDismissDisabled(!hasCompletedOnboarding)`.
   - Refactor `Musaidi/Views/SettingsView.swift`:
     - Add "جولة في الميزات والأذونات" button in Section "الميكروفون والإشعارات" to allow replaying the tour at any time.

4. Project Regeneration & Verification
   - Run `python3 scripts/generate_project.py` to regenerate `Musaidi.xcodeproj`. Verify terminal reports all sources registered.
   - Run SPM tests: `bash scripts/test_core.sh`.
   - Run Xcode tests sequentially:
     `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project Musaidi.xcodeproj -scheme Musaidi -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:MusaidiTests -jobs 1 -parallel-testing-enabled NO`
   - Immediately shut down simulator:
     `xcrun simctl shutdown all`
     `xcrun simctl list devices booted` (verify 0 booted)

5. Git Commit
   - Commit all changes cleanly on `feature/musaidi-roadmap-improvements`:
     `git add Musaidi/ MusaidiTests/ Musaidi.xcodeproj/`
     `git commit -m "feat: presentation modularity, deduplication, and onboarding (R-09, R-10, R-17)"`

6. Write `handoff.md` in `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_rm5/handoff.md` and send completion message to parent (`cbe56ea0-22f3-4b98-8221-58c19d062300`).

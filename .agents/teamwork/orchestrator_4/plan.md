# Plan: Musaidi Roadmap — Milestone 5 (Presentation Modularity & Onboarding) & Milestone 6

## Target Roadmap Items (Milestone 5)

1. **R-09: Decompose HomeView.swift into modular component files**
   - Location: `Musaidi/Views/HomeView.swift` (currently large multi-concern file).
   - Target Components to extract under `Musaidi/Views/Components/`:
     - `WaveformVisualizer.swift`: Audio waveform rendering and stateful animation.
     - `QuickPromptChipsView.swift`: Quick prompt chips and action selectors.
     - `TodayProductivityHighlightsCard.swift`: Productivity card and summary stats.
   - Refactor `HomeView.swift` to assemble these subviews cleanly.

2. **R-10: Consolidate duplicated project filter and snooze views**
   - Locations: `RemindersView.swift`, `LibraryView.swift`, `ItemRow.swift`.
   - Implement reusable components under `Musaidi/Views/Components/`:
     - `ProjectFilterBar.swift`: Standardized Arabic project filter chip selector.
     - `CustomSnoozeSheet.swift`: Standardized snooze duration picker.
   - Replace ad-hoc implementations across `RemindersView`, `LibraryView`, and `ItemRow`.

3. **R-17: Add first-launch onboarding sheet and permission priming**
   - Location: `Musaidi/Views/RootView.swift` and new `Musaidi/Views/OnboardingView.swift`.
   - Feature: Beautiful, friendly Arabic onboarding flow explaining voice capture, privacy, and local storage.
   - Prime microphone, speech recognition, and notification permissions before triggering iOS system authorization dialogs.
   - Wire with `@AppStorage("hasCompletedOnboarding")` to present on first launch only.

---

## Execution Steps (Milestone 5)

### Phase 1: Investigation (3 Explorers in parallel)
- `teamwork_explorer_rm5_1`: Investigate R-09 (`HomeView.swift`, component boundaries, view state passing, accessibility reduce motion).
- `teamwork_explorer_rm5_2`: Investigate R-10 (`RemindersView.swift`, `LibraryView.swift`, `ItemRow.swift`, shared filter state, snooze sheet inputs).
- `teamwork_explorer_rm5_3`: Investigate R-17 (`RootView.swift`, permission priming patterns, `@AppStorage`, localized Arabic onboarding strings).

### Phase 2: Implementation (1 Worker)
- `teamwork_worker_rm5`:
  - Implement components in `Musaidi/Views/Components/`.
  - Refactor `HomeView.swift`, `RemindersView.swift`, `LibraryView.swift`, `ItemRow.swift`.
  - Implement `OnboardingView.swift` and integrate into `RootView.swift`.
  - Run `bash scripts/test_core.sh`.
  - Run simulator tests and shut down simulator.
  - Commit changes cleanly on `feature/musaidi-roadmap-improvements`.

### Phase 3: Review & Adversarial Challenge (2 Reviewers + 2 Challengers)
- `teamwork_reviewer_rm5_1` & `teamwork_reviewer_rm5_2`: Review UI architecture, state bindings, RTL layout, accessibility.
- `teamwork_challenger_rm5_1` & `teamwork_challenger_rm5_2`: Challenge edge cases (onboarding dismiss, filter transitions, snooze selections, empty states).

### Phase 4: Forensic Audit (1 Auditor)
- `teamwork_auditor_rm5_1`: Verify genuine implementations, no regressions, clean audit verdict.

### Phase 5: Gate Status Check
- Ensure all criteria pass before proceeding to Milestone 6.

---

## Target Roadmap Items (Milestone 6)

1. **Full Regression Verification & Release IPA Build**
   - Run 100% SPM core tests (`bash scripts/test_core.sh`).
   - Run full sequential Xcode test suite.
   - Verify 0 booted simulators remaining.
   - Build final unsigned IPA (`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/build_ipa.sh`).
   - Report final completion to Sentinel for the independent Victory Audit.

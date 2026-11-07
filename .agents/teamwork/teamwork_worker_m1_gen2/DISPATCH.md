# DISPATCH: teamwork_worker_m1_gen2 — Milestone 0 & 1 Implementation

## Objective
Implement Milestone 0 (Git repository baseline & branch setup) and Milestone 1 (UI/UX & Sensory Wins: R-01, R-02, R-03, R-18, R-21) strictly following the verified specifications and code diffs from the three Explorers.

## Mandatory Inputs (Read these first!)
- `ORIGINAL_REQUEST.md`: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md`
- `PROJECT.md`: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_2/PROJECT.md`
- Explorer 1 Report (M0, R-01, R-02): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m1_1_gen2/handoff.md` and `analysis.md`
- Explorer 2 Report (R-03, R-18): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m1_2_gen2/handoff.md` and `analysis.md`
- Explorer 3 Report (R-21 Earcons, Verification): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m1_3_gen2/handoff.md` and `analysis.md`

## Detailed Implementation Tasks

### 1. Milestone 0: Git Baseline & Dedicated Branch
1. Append `/main` to `/Users/sakhr/projects/ai_voice_assistant/.gitignore` so the 215 KB arm64 binary is ignored.
2. Initialize git repository:
   ```bash
   git init
   git config user.name "Sakhr"
   git config user.email "sakhr@musaidi.local"
   git add .
   git commit -m "chore: baseline codebase before roadmap improvements"
   git checkout -b feature/musaidi-roadmap-improvements
   ```

### 2. R-01: Fix RTL Directional Chevron Glyph
- Target: `Musaidi/Views/Theme.swift:126-129`
- Replace `Image(systemName: "chevron.backward")` with:
  ```swift
  Image(systemName: "chevron.forward")
      .font(.caption2.bold())
      .foregroundStyle(Theme.border)
      .padding(.top, 4)
      .accessibilityHidden(true)
  ```

### 3. R-02: Enforce accessibilityReduceMotion
- Target: `Musaidi/Views/HomeView.swift`
- In `AudioWaveformVisualizer`:
  - Add `@Environment(\.accessibilityReduceMotion) private var reduceMotion`
  - In `.onAppear`: guard `guard !reduceMotion else { return }`
  - In capsule animation: `.animation(reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.65).delay(Double(index) * 0.015), value: currentLevel)`
- In `HeroBreathingHalo`:
  - Add `@Environment(\.accessibilityReduceMotion) private var reduceMotion`
  - In `.onAppear`: guard `guard !reduceMotion else { return }`
- In `HomeView`:
  - Add `@Environment(\.accessibilityReduceMotion) private var reduceMotion`
  - Hero button spring animation: `.animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78), value: store.recorder.isRecording)`

### 4. R-03: In-Place "Thinking" State on Hero Card
- Target: `Musaidi/Views/HomeView.swift` and `Musaidi/Views/PendingRow.swift`
- In `HeroRecordButtonContent`:
  - Add `var isProcessing: Bool = false`
  - Branch logic:
    ```swift
    if recorder.isRecording {
        // Active recording UI
    } else if isProcessing {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(Theme.onAction)
            Text("جارٍ فهم التسجيل وترتيبه…")
                .font(.headline)
                .foregroundStyle(Theme.onAction)
            Text("لحظات ويظهر في قائمتك")
                .font(.caption)
                .foregroundStyle(Theme.onAction.opacity(0.8))
        }
        .padding(.vertical, 24)
        .frame(minHeight: 180)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("جارٍ فهم التسجيل وترتيبه بواسطة الذكاء الاصطناعي")
    } else {
        // Idle recording button
    }
    ```
- In `HomeView.swift`:
  - Pass `isProcessing: store.isProcessing || store.isSaving` to `HeroRecordButtonContent`
  - Disable button when recording OR processing:
    `.disabled((!store.canAcceptCapture && !store.recorder.isRecording) || store.isProcessing || store.isSaving)`
- In `PendingRow.swift:28`:
  - Show `ProgressView()` during `.committing && store.isSaving`

### 5. R-18: Persistent Sticky Offline Banner
- Target: `Musaidi/Views/HomeView.swift`
- Add `OfflineStatusBanner` component
- Pin banner via `.safeAreaInset(edge: .top, spacing: 0)` on `HomeView`'s `ScrollView` when `!store.connectivity.isOnline`
- Clean up redundant offline text from footnote below text input

### 6. R-21: Acoustic Confirmation Earcons
- Target: `Musaidi/Services/Haptics.swift` and `Musaidi/Views/SettingsView.swift`
- In `Haptics.swift`:
  - Implement `Earcons` enum using `AudioServicesPlaySystemSound(1113)` for start, `1114` for stop, `1025` for success, `1053` for warning.
  - Wire into `Haptics.playRecordStart()` and `Haptics.playRecordStop()`
  - Respect `UserDefaults.standard.bool(forKey: "acousticEarconsEnabled")` (defaulting to true)
- In `SettingsView.swift`:
  - Add Sensory section toggle `@AppStorage("acousticEarconsEnabled") private var acousticEarconsEnabled: Bool = true`

### 7. Scheme Build Order (if needed)
- Ensure `parallelizeBuildables="YES"` in `Musaidi.xcodeproj/xcshareddata/xcschemes/Musaidi.xcscheme` to prevent cycle errors.

### 8. Verification & Commit
- Run `bash scripts/test_core.sh` (must pass 114 tests)
- Run `python3 scripts/generate_project.py`
- Run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Musaidi.xcodeproj -scheme Musaidi -configuration Debug -destination 'generic/platform=iOS' -jobs 1 CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY='' build`
- Commit all changes:
  ```bash
  git status
  git commit -am "feat(m1): implement UI/UX and sensory roadmap improvements (R-01, R-02, R-03, R-18, R-21)"
  ```

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Output Requirements
Write a complete `handoff.md` in `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_m1_gen2/` with:
- Summary of files changed
- Exact build and test command outputs
- Git status and current branch output
When done, notify parent orchestrator via `send_message`.

## 2026-11-07T18:46:44Z
You are teamwork_worker_m1_gen2.
Your working directory is: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_m1_gen2/
Read your assignment in: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_m1_gen2/DISPATCH.md

MANDATORY: Read /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md before starting work.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Your task is to implement Milestone 0 and Milestone 1:
1. M0: Append `/main` to `.gitignore`, initialize git, set user.name ("Sakhr") and user.email ("sakhr@musaidi.local"), commit baseline, checkout `feature/musaidi-roadmap-improvements`.
2. R-01: Fix RTL chevron in `Musaidi/Views/Theme.swift:126-129` to `chevron.forward` + `.accessibilityHidden(true)`.
3. R-02: Enforce `accessibilityReduceMotion` in `Musaidi/Views/HomeView.swift` (visualizer, halo, button spring).
4. R-03: In-place "Thinking" state on hero card in `Musaidi/Views/HomeView.swift` and `PendingRow.swift`.
5. R-18: Persistent sticky offline banner on `HomeView.swift`.
6. R-21: Acoustic earcons in `Musaidi/Services/Haptics.swift` and toggle in `SettingsView.swift`.
7. Scheme build order fix in `scripts/generate_project.py` or `.xcscheme` if needed.
8. Verify with `bash scripts/test_core.sh`, `python3 scripts/generate_project.py`, and `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild ...`.
9. Commit changes to branch `feature/musaidi-roadmap-improvements`.

Write a complete `handoff.md` in your working directory and notify me with `send_message` when done.

## 2026-11-07T18:57:54Z
**Context**: Milestone 1 Implementation (M0, R-01, R-02, R-03, R-18, R-21)
**Content**: Checking in on progress. It has been 10 minutes since dispatch.
**Action**: Please update your progress.md with current status and reply with an estimated completion or any blockers you are encountering.

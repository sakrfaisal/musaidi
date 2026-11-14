# Dispatch: Explorer 3 for Milestone 3 (R-22: Clean Dual Test Compilation in Project Generator)

## Objective
Investigate R-22: In `scripts/generate_project.py:33`, `test_sources` appends `Tests/MusaidiCoreTests` to the host application's test target (`MusaidiTests.xctest`), causing duplicate compilation of `MusaidiCoreTests` both in SPM (`bash scripts/test_core.sh`) and inside Xcode. Investigate the project generation script, target membership, symbols, build performance, and propose a clean separation where `MusaidiCoreTests` is built via SPM/core target and `MusaidiTests` focuses on app-layer tests.

## Inputs
- Scope Document: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_3/PROJECT.md`
- Master Plan: `/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md`
- Original Request: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md`
- Target Files: `scripts/generate_project.py`, `scripts/test_core.sh`, `Package.swift`, `Musaidi.xcodeproj`

## Constraints
- Read-only investigation — DO NOT modify source code or run heavy commands directly.
- Apple M1 8GB RAM: Keep resource use modest.
- Output your full analysis and handoff report in your working directory.


## 2026-11-07T23:25:32Z
You are teamwork_explorer (Explorer 3 for Milestone 3).
Your working directory is: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm3_3/
Your parent conversation ID is: c3f04717-22f1-4c4a-8fef-aee1600666ef

MANDATORY: Read the Original User Request before starting work:
Path: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md
Also read:
- Scope Document: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_3/PROJECT.md
- Master Plan: /Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md
- Your dispatch instructions: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_rm3_3/DISPATCH.md

Assignment:
Investigate R-22: Clean up dual test compilation in `scripts/generate_project.py:33`.
Analyze:
1. Line 33 of `scripts/generate_project.py` where `Tests/MusaidiCoreTests` is added to `test_sources`.
2. How `MusaidiCoreTests` is compiled: currently both via SPM (`test_core.sh` / `swift test`) and Xcode test bundle (`MusaidiTests.xctest`).
3. Impact on build times, duplicate symbol risks, and developer experience.
4. How `MusaidiCore` package is integrated into the Xcode project. Does `MusaidiTests` need to compile `MusaidiCoreTests` directly, or can SPM manage `MusaidiCoreTests` while `MusaidiTests` focuses on host app tests?
5. Propose the exact modification to `scripts/generate_project.py` and test commands to ensure clean separation, fast builds, and zero test regression.

Constraints:
- READ-ONLY investigation: do NOT modify any source code files.
- Keep CPU and memory usage modest (Apple M1 8GB RAM).
- Write your findings to `analysis.md` and `handoff.md` in your working directory.
- Report back when done with send_message.

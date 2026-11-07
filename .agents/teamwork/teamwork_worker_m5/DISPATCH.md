## 2026-11-01T14:55:31Z

You are the Milestone 5 Implementation & Release Packaging Worker for Musaidi native iOS AI voice assistant.

## Working Directory
`/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_m5/`

## Mandatory Documents to Read First
1. `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md` (Read first verbatim)
2. `/Users/sakhr/projects/ai_voice_assistant/PROJECT.md`
3. `/Users/sakhr/projects/ai_voice_assistant/TEST_INFRA.md`
4. `/Users/sakhr/projects/ai_voice_assistant/TEST_READY.md`

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All verification runs and packaging commands must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Local Machine Constraints (Apple M1, 8 GB RAM)
- Keep CPU and memory use modest.
- Run builds and tests sequentially (`-jobs 1`).
- Never run more than one simulator at a time. Before running any simulator checks, verify booted devices with `xcrun simctl list devices booted`. Shut down any simulator started for your checks (`xcrun simctl shutdown <device>` / quit Simulator.app) so 0 booted devices remain.
- Set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` for all `swift` and `xcodebuild` invocations.

## Scope of Execution
1. **Tier 1-4 E2E Test Suite Execution**:
   - Run SPM Core tests: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/test_core.sh`
   - Run iOS app target tests: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Musaidi.xcodeproj -scheme Musaidi -destination 'generic/platform=iOS Simulator' -jobs 1 CODE_SIGNING_ALLOWED=NO test-without-building`
   - Run empirical adversarial harnesses: `swift scripts/m4_adversarial_oracle_stress.swift` and `swift scripts/adversarial_oracle_stress.swift`
   - Record exact test counts, suite names, execution times, and zero failures.
2. **Tier 5 Adversarial Coverage Hardening**:
   - Verify code coverage of newly added features and ensure no untested code paths.
3. **Headless Release IPA Build**:
   - Execute: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/build_ipa.sh`
   - Verify that `build/ios/Musaidi-unsigned.ipa` is successfully produced, verifies cleanly via `unzip -tq`, contains the `arm64` binary slice, and has correct localized display names.
4. **Machine Cleanliness**:
   - Ensure 0 booted simulators: `xcrun simctl list devices booted`.

## Deliverables
- Keep `progress.md` updated with liveness timestamps.
- Write `handoff.md` with full details (Observation, Logic Chain, Caveats, Conclusion, Verification Method).
- Send completion message to parent upon finishing.

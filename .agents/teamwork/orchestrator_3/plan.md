# Plan: Musaidi Roadmap — Milestone 3 (Core Domain Extraction & Decoupling)

## Target Roadmap Items
1. **R-11: Move `extractStructuredNotes` to `MusaidiCore`**
   - Extract regex parsing and Arabic list extraction logic from `Musaidi/Models/Models.swift:83-181` into a new pure Swift module `Sources/MusaidiCore/StructuredNotesExtractor.swift`.
   - Implement `StructuredNotesExtractor.extract(from transcript: String) -> [String]`.
   - Add unit test suite `Tests/MusaidiCoreTests/StructuredNotesExtractorTests.swift` covering Arabic bullet points, ordinals (أولاً، ثانياً), numeric lists, mixed text, and empty inputs.
   - Refactor `SavedItem.extractStructuredNotes(from:)` in `Models.swift` to delegate to `StructuredNotesExtractor.extract(from:)`.

2. **R-12: Decouple `Models.swift` from `Theme.date`**
   - Inspect `Musaidi/Models/Models.swift:203` and `241` where `Theme.date(due)` is called.
   - Replace with Foundation `due.formatted(...)` or standard `DateFormatter` to eliminate the layer inversion between data model and UI design system.

3. **R-22: Clean up dual test compilation in project generator**
   - In `scripts/generate_project.py:33`, `Tests/MusaidiCoreTests` is added to `MusaidiTests.xctest`.
   - Update `generate_project.py` so that `MusaidiCoreTests` is compiled once (via SPM / core test target), avoiding duplicate symbols and compilation overhead, while ensuring all tests continue to pass seamlessly.
   - Regenerate `Musaidi.xcodeproj` via `python3 scripts/generate_project.py`.

## Execution Steps

### Phase 1: Investigation (3 Explorers in parallel)
- `teamwork_explorer_m3_1`: Investigate R-11 (`Models.swift:83-181`, `MusaidiCore/`, existing tests, exact signature and behaviors).
- `teamwork_explorer_m3_2`: Investigate R-12 (`Models.swift:203, 241`, how `Theme.date` is used, callers of formatted string, how to cleanly decouple).
- `teamwork_explorer_m3_3`: Investigate R-22 (`scripts/generate_project.py:33`, PBXProject test targets, impact on Xcode build and test commands).

### Phase 2: Implementation (1 Worker)
- `teamwork_worker_m3`:
  - Implement `Sources/MusaidiCore/StructuredNotesExtractor.swift` and `Tests/MusaidiCoreTests/StructuredNotesExtractorTests.swift`.
  - Refactor `Musaidi/Models/Models.swift` to delegate note extraction and decouple from `Theme.date`.
  - Update `scripts/generate_project.py`, regenerate project.
  - Run `bash scripts/test_core.sh`.
  - Run simulator unit tests and verify 0 booted simulators left.
  - Commit changes with clear git message.

### Phase 3: Review & Adversarial Verification (2 Reviewers + 2 Challengers)
- `teamwork_reviewer_m3_1` & `teamwork_reviewer_m3_2`: Review code changes, architecture, boundary separation, test coverage.
- `teamwork_challenger_m3_1` & `teamwork_challenger_m3_2`: Stress test Arabic regexes, boundary cases, date format localized tests, project generation integrity.

### Phase 4: Forensic Audit (1 Auditor)
- `teamwork_auditor_m3_1`: Static analysis, no hardcoding, genuine SPM tests, clean audit verdict.

### Phase 5: Milestone Gate & Commit
- Evaluate verdicts in `GATE_STATUS.md`.
- Mark Milestone 3 as DONE.

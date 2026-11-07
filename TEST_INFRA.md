# E2E Test Infra: Musaidi (مساعدي)

## Test Philosophy
- Opaque-box, requirement-driven. Derives strictly from user requirements and specifications.
- Methodology: Category-Partition, Boundary Value Analysis (BVA), Pairwise Combinatorial Testing, and Real-World Workload Testing.
- Execution: Lightweight automated Swift test scripts and suites running sequentially with minimal CPU and memory impact (`-jobs 1`).

## Feature Inventory & Test Mapping
| # | Feature | Source | Tier 1 (Coverage) | Tier 2 (Boundary) | Tier 3 (Pairwise) | Tier 4 (Workload) |
|---|---------|--------|:-----------------:|:-----------------:|:-----------------:|:-----------------:|
| 1 | Live Audio Metering | PROJECT §1 | 5 | 5 | ✓ | ✓ |
| 2 | Dynamic Waveform Visualizer | PROJECT §2 | 5 | 5 | ✓ | ✓ |
| 3 | Multisensory Haptics Engine | PROJECT §3 | 5 | 5 | ✓ | ✓ |
| 4 | VoiceOver Live Announcements | PROJECT §4 | 5 | 5 | ✓ | ✓ |
| 5 | Adaptive Action Color | PROJECT §5 | 5 | 5 | ✓ | ✓ |
| 6 | Uniform Sheet & Form Styling | PROJECT §6 | 5 | 5 | ✓ | ✓ |
| 7 | Expanded Touch Targets (>=44pt) | PROJECT §7 | 5 | 5 | ✓ | ✓ |
| 8 | AX Dynamic Type Flexibility | PROJECT §8 | 5 | 5 | ✓ | ✓ |
| 9 | Quick Snooze Presets Menu | PROJECT §9 | 5 | 5 | ✓ | ✓ |
| 10 | Native Swipe Actions | PROJECT §10 | 5 | 5 | ✓ | ✓ |
| 11 | Instant Search & Filter | PROJECT §11 | 5 | 5 | ✓ | ✓ |
| 12 | Dismiss Rejected Captures | PROJECT §12 | 5 | 5 | ✓ | ✓ |
| 13 | Saved Audio Playback & Speed | PROJECT §13 | 5 | 5 | ✓ | ✓ |
| 14 | Assistant Persona & Style | PROJECT §14 | 5 | 5 | ✓ | ✓ |
| 15 | Quick Voice Action Chips | PROJECT §15 | 5 | 5 | ✓ | ✓ |
| 16 | Item Share & Markdown Export | PROJECT §16 | 5 | 5 | ✓ | ✓ |
| 17 | Today's Productivity Highlights | PROJECT §17 | 5 | 5 | ✓ | ✓ |

## Test Architecture
- Test Runner: `scripts/test_core.sh` for unit/core tests; custom E2E runner for end-to-end user flows.
- Pass/Fail Semantics: Exit code 0 on all tests passing.
- Memory & Hardware Constraints: Single-thread execution (`-j 1`), zero simulator bloat, modest RAM profile.

## Coverage Thresholds
- Tier 1: ≥5 test cases per feature (isolated functional verification)
- Tier 2: ≥5 boundary & corner test cases per feature (extremes, empty strings, null states, limits)
- Tier 3: Pairwise feature combinations
- Tier 4: Real-world user scenario workloads

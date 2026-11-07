import os
import re

REPO_ROOT = "/Users/sakhr/projects/ai_voice_assistant"

with open(os.path.join(REPO_ROOT, "PROJECT_REVIEW.md"), "r", encoding="utf-8") as f:
    text = f.read()

# Build map of all actual files in repo
actual_files = set()
for root, dirs, files in os.walk(REPO_ROOT):
    if any(p in root for p in [".git", ".agents", ".build", "build"]):
        continue
    for f in files:
        rel = os.path.relpath(os.path.join(root, f), REPO_ROOT)
        actual_files.add(rel)
        actual_files.add(f)
    for d in dirs:
        if d.endswith(".xcassets"):
            rel = os.path.relpath(os.path.join(root, d), REPO_ROOT)
            actual_files.add(rel)
            actual_files.add(d)

# Find all file references with backticks: `path/to/file.ext`
# Also find references in tables or plain text
pattern = re.compile(r'`([A-Za-z0-9_\-\./]+\.(?:swift|py|sh|plist|xcassets|xcstrings|strings|xctest))`')
matches = pattern.findall(text)

# Also find in tables: e.g. `Musaidi/Services/AudioRecorder.swift:40-44`
pattern_with_line = re.compile(r'`?([A-Za-z0-9_\-\./]+\.(?:swift|py|sh|plist|xcassets|xcstrings|strings|xctest))(?::[0-9,\s\-]+)?`?')

all_refs = set(matches)
for m in pattern_with_line.finditer(text):
    all_refs.add(m.group(1))

# Exclude false positives like .shared or method calls
all_refs = {r for r in all_refs if not r.endswith(".sh") and not r.endswith(".shared")}

print(f"Total unique referenced files: {len(all_refs)}")

existing = []
proposed_or_missing_acknowledged = []
unresolved = []

# List of explicitly proposed files or acknowledged missing files in the review:
known_proposed_or_missing = {
    "Musaidi/Views/Components/ProjectFilterBar.swift": "Proposed in R-10 / Rec 4",
    "Musaidi/Views/Components/CustomSnoozeSheet.swift": "Proposed in R-10 / Rec 4",
    "Musaidi/Views/Components/WaveformVisualizer.swift": "Proposed in Rec 3",
    "Musaidi/Views/Components/QuickPromptChipsView.swift": "Proposed in Rec 3",
    "Musaidi/Views/Components/TodayProductivityHighlightsCard.swift": "Proposed in Rec 3",
    "Musaidi/Views/Components/OnboardingView.swift": "Proposed in R-17 / Rec 2",
    "Sources/MusaidiCore/StructuredNotesExtractor.swift": "Proposed in R-11 / Rec 2",
    "Musaidi/Resources/Localizable.xcstrings": "Noted as missing in UI-W3 / Rec 3 / R-19",
    "Localizable.xcstrings": "Noted as missing in Section 4.6 & UI-W3",
    "Localizable.strings": "Noted as missing in Section 4.6",
    "MusaidiTests.xctest": "Xcode test bundle target name cited in Section 2.1 & A-W8",
}

for ref in sorted(all_refs):
    # Check if direct match
    if ref in actual_files:
        existing.append(ref)
    elif os.path.basename(ref) in actual_files:
        existing.append(ref)
    elif ref in known_proposed_or_missing:
        proposed_or_missing_acknowledged.append((ref, known_proposed_or_missing[ref]))
    else:
        unresolved.append(ref)

print(f"\nExisting files cited ({len(existing)}):")
for r in existing:
    print(f"  [OK] {r}")

print(f"\nProposed / Acknowledged missing files ({len(proposed_or_missing_acknowledged)}):")
for r, reason in proposed_or_missing_acknowledged:
    print(f"  [INTENDED] {r} -> {reason}")

print(f"\nUnresolved / Broken citations ({len(unresolved)}):")
for r in unresolved:
    print(f"  [ERROR] {r}")

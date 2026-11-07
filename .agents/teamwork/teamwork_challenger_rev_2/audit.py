import os
import re
import sys

REVIEW_PATH = "/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md"
REPO_ROOT = "/Users/sakhr/projects/ai_voice_assistant"

with open(REVIEW_PATH, "r", encoding="utf-8") as f:
    content = f.read()
    lines = content.splitlines()

print(f"Total lines in PROJECT_REVIEW.md: {len(lines)}")

# 1. Check placeholders
placeholders = ["TODO", "FIXME", "[TBD]", "TBD", "lorem ipsum", "LOREM IPSUM", "XXX", "PLACEHOLDER"]
found_placeholders = []
for idx, line in enumerate(lines, 1):
    for ph in placeholders:
        if ph in line:
            # check if it's not a false positive like "TODO" in another context
            found_placeholders.append((idx, ph, line.strip()))

print(f"Placeholders found: {len(found_placeholders)}")
for item in found_placeholders:
    print(f"  Line {item[0]}: [{item[1]}] {item[2]}")

# 2. Extract Headings and check sentence case
print("\n--- Heading Audit ---")
heading_pattern = re.compile(r'^(#{1,6})\s+(.+)$')
headings = []
for idx, line in enumerate(lines, 1):
    m = heading_pattern.match(line)
    if m:
        level = len(m.group(1))
        text = m.group(2).strip()
        headings.append((idx, level, text))

def is_title_case(text):
    # Strip markdown formatting, backticks, citations, etc.
    clean = re.sub(r'\(.*?\)', '', text)
    clean = re.sub(r'[`*_]', '', clean)
    words = clean.split()
    if len(words) <= 1:
        return False
    # If more than half the words (ignoring short articles/prepositions) are capitalized, it might be Title Case
    # In sentence case, only the first word and proper nouns (like Swift, Musaidi, iOS, UI, UX, Gemini, Arabic, Apple, SPM, etc.) are capitalized.
    # Let's inspect all headings directly.
    return False

for idx, level, text in headings:
    print(f"L{idx:3d} (H{level}): {text}")

# 3. Extract citations: file paths with optional line numbers
# e.g., `Musaidi/Services/AudioRecorder.swift:40-44`
# or `Musaidi/Views/Theme.swift:126-129`
print("\n--- Citation Extraction ---")
# Pattern to match file references in backticks or text
# Usually looks like `path/to/file.ext(:lines)?`
citation_pattern = re.compile(r'(`?([A-Za-z0-9_\-\./]+\.(?:swift|py|sh|plist|xcassets|xcstrings|md|json))(?::([0-9,\s\-]+))?`?)')

all_citations = []
for idx, line in enumerate(lines, 1):
    for match in citation_pattern.finditer(line):
        full_match = match.group(1)
        file_path = match.group(2)
        line_ref = match.group(3)
        all_citations.append((idx, file_path, line_ref, line.strip()))

# Deduplicate files and check existence
unique_files = sorted(list(set(c[1] for c in all_citations)))
print(f"Total citations found: {len(all_citations)}")
print(f"Unique files cited: {len(unique_files)}")

missing_files = []
existing_files = []
for f in unique_files:
    full_p = os.path.join(REPO_ROOT, f)
    # Check if exists as file or dir (xcassets is a dir)
    if os.path.exists(full_p):
        existing_files.append(f)
    else:
        # Check if f exists anywhere in repo or if relative to Musaidi/
        missing_files.append(f)

print(f"Existing files ({len(existing_files)}):")
for f in existing_files:
    print(f"  [EXISTS] {f}")

print(f"\nMissing files ({len(missing_files)}):")
for f in missing_files:
    print(f"  [MISSING] {f}")

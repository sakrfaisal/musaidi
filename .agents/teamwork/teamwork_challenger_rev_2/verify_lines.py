import os
import re

REPO_ROOT = "/Users/sakhr/projects/ai_voice_assistant"

# Build file map
file_map = {}
for root, dirs, files in os.walk(REPO_ROOT):
    if any(p in root for p in [".git", ".agents", ".build", "build"]):
        continue
    for f in files:
        rel = os.path.relpath(os.path.join(root, f), REPO_ROOT)
        file_map[f] = rel
        file_map[rel] = rel
    for d in dirs:
        if d.endswith(".xcassets"):
            rel = os.path.relpath(os.path.join(root, d), REPO_ROOT)
            file_map[d] = rel
            file_map[rel] = rel

with open(os.path.join(REPO_ROOT, "PROJECT_REVIEW.md"), "r", encoding="utf-8") as f:
    review_lines = f.readlines()

# Regex to find citations with line numbers
# e.g. `Musaidi/Services/AudioRecorder.swift:40-44`
# or `AudioRecorder.swift:40-44`
# or `AppStore.swift:591-595`
# or `Models.swift:203, 241`
cite_regex = re.compile(r'(`?([A-Za-z0-9_\-\./]+\.(?:swift|py|sh|plist|xcassets))(?::([0-9,\s\-]+))?`?)')

citations = []
for idx, line in enumerate(review_lines, 1):
    for match in cite_regex.finditer(line):
        full_match = match.group(1)
        raw_path = match.group(2)
        lines_spec = match.group(3)
        citations.append({
            "review_line": idx,
            "raw_path": raw_path,
            "lines_spec": lines_spec,
            "context": line.strip()
        })

print(f"Total citations detected: {len(citations)}")

# Let's inspect citations with line specs
sampled = [c for c in citations if c["lines_spec"]]
print(f"Citations with line specifications: {len(sampled)}")

def resolve_file(raw):
    if raw in file_map:
        return file_map[raw]
    base = os.path.basename(raw)
    if base in file_map:
        return file_map[base]
    return None

def parse_line_ranges(spec):
    # e.g. "40-44" or "203, 241" or "575-578, 642-645" or "153"
    ranges = []
    parts = spec.split(",")
    for p in parts:
        p = p.strip()
        if "-" in p:
            start, end = p.split("-", 1)
            try:
                ranges.append((int(start.strip()), int(end.strip())))
            except ValueError:
                pass
        else:
            try:
                val = int(p.strip())
                ranges.append((val, val))
            except ValueError:
                pass
    return ranges

audit_results = []
for c in sampled:
    resolved = resolve_file(c["raw_path"])
    if not resolved:
        audit_results.append({
            "citation": c,
            "status": "FILE_NOT_FOUND",
            "snippet": None
        })
        continue
    
    full_path = os.path.join(REPO_ROOT, resolved)
    with open(full_path, "r", encoding="utf-8") as sf:
        source_lines = sf.readlines()
    
    ranges = parse_line_ranges(c["lines_spec"])
    snippets = []
    for start, end in ranges:
        # 1-indexed
        actual_lines = source_lines[max(0, start-1):min(len(source_lines), end)]
        snippets.append({
            "range": f"{start}-{end}",
            "text": "".join(actual_lines).strip()
        })
    
    audit_results.append({
        "citation": c,
        "resolved_file": resolved,
        "status": "OK",
        "snippets": snippets
    })

print(f"\nAudit completed. Total sampled with lines: {len(audit_results)}")
for r in audit_results:
    c = r["citation"]
    if r["status"] == "FILE_NOT_FOUND":
        print(f"FAILED: {c['raw_path']} (review L{c['review_line']})")
    else:
        print(f"PASS: {c['raw_path']}:{c['lines_spec']} -> {r['resolved_file']}")
        for s in r["snippets"]:
            first_line = s['text'].splitlines()[0] if s['text'] else "<EMPTY>"
            print(f"    [{s['range']}]: {first_line[:80]}")

import os
import re

REPO_ROOT = "/Users/sakhr/projects/ai_voice_assistant"

repo_files = {}
for root, dirs, files in os.walk(REPO_ROOT):
    # Skip .git and .agents
    if ".git" in root or ".agents" in root:
        continue
    for f in files:
        rel = os.path.relpath(os.path.join(root, f), REPO_ROOT)
        repo_files[f] = rel
        repo_files[rel] = rel

print(f"Total repo files cataloged: {len(repo_files)}")
for k, v in sorted(repo_files.items()):
    if "/" in k:  # relative path
        print(f"  {k}")

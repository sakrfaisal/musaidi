import re

REVIEW_PATH = "/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md"

with open(REVIEW_PATH, "r", encoding="utf-8") as f:
    text = f.read()

# Find all R-XX in the roadmap
roadmap_items = re.findall(r'\*\*R-(\d+)\*\*', text)
print(f"Total roadmap items found: {len(roadmap_items)}")
numbers = [int(x) for x in roadmap_items]
print(f"Numbers sequence: {numbers}")
expected = list(range(1, 23))
if numbers == expected:
    print("Roadmap sequence R-01 to R-22 is COMPLETE and CONTIGUOUS.")
else:
    print("Discrepancy in roadmap sequence!")

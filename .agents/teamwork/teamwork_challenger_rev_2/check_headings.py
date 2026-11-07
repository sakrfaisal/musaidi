import re

REVIEW_PATH = "/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md"

with open(REVIEW_PATH, "r", encoding="utf-8") as f:
    lines = f.readlines()

heading_re = re.compile(r'^(#{1,6})\s+(.+)$')

allowed_proper_nouns = {
    "Musaidi", "iOS", "Swift", "SwiftData", "SwiftUI", "UIKit", "Gemini", "Apple",
    "AirPods", "AVAudioSession", "AVFoundation", "MainActor", "REST", "API", "JSON",
    "UUID", "WAV", "PCM", "AAC", "M4A", "Base64", "HTTP", "POST", "LLM",
    "SearchMatcher", "SavePipeline", "AudioRecorder", "AudioFiles", "AudioPlaybackCoordinator",
    "NotificationService", "ReminderTimePolicy", "AppStore", "God", "Object", "Massive", "View",
    "HomeView", "RemindersView", "LibraryView", "SettingsView", "RootView", "Theme", "ItemRow",
    "ItemSummary", "ItemDetailView", "PendingRow", "MusaidiCore", "MusaidiAlarmWidget", "Live", "Activity",
    "UIBackgroundTaskIdentifier", "NWPathMonitor", "SFSpeechRecognizer", "UNNotificationCategory",
    "SPM", "Xcode", "HIG", "WCAG", "AAA", "RTL", "LTR", "Dynamic", "Island", "Lock", "Screen",
    "Home", "Screen", "String", "Catalogs", "Color", "Sets", "Canvas", "GPU", "Gaussian",
    "Capture", "SavedItem", "Project", "Single", "Responsibility", "Principle", "MPEG-4",
    "Alef", "Teh", "Marbuta", "Maksura", "Harakat", "Tashkeel", "Tatweel", "Eastern", "Persian",
    "VoiceOver", "Linear", "Mono", "English", "Arabic", "Saudi", "GCC", "Western"
}

suspicious_headings = []
for idx, line in enumerate(lines, 1):
    m = heading_re.match(line)
    if not m:
        continue
    level = len(m.group(1))
    text = m.group(2).strip()
    
    # Strip leading numbers like "1. ", "2. ", etc.
    stripped = re.sub(r'^\d+\.\s*', '', text)
    # Strip backticks
    stripped = re.sub(r'`[^`]+`', '', stripped)
    # Strip parentheses content like "(area 1)"
    stripped = re.sub(r'\(.*?\)', '', stripped)
    
    words = re.findall(r'\b[A-Za-z]+\b', stripped)
    if not words:
        continue
    
    # Check words beyond the first word
    capitalized_non_proper = []
    for w in words[1:]:
        if w[0].isupper() and w not in allowed_proper_nouns:
            capitalized_non_proper.append(w)
            
    if capitalized_non_proper:
        suspicious_headings.append((idx, level, text, capitalized_non_proper))

print(f"Total headings checked: {sum(1 for l in lines if heading_re.match(l))}")
print(f"Suspicious headings flagged: {len(suspicious_headings)}")
for idx, level, text, flagged in suspicious_headings:
    print(f"Line {idx} (H{level}): '{text}' -> Flagged words: {flagged}")

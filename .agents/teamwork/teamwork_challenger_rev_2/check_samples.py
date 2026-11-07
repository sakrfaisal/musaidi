import os

REPO_ROOT = "/Users/sakhr/projects/ai_voice_assistant"

test_samples = [
    {
        "id": "Sample 1 (Area 1)",
        "file": "Musaidi/Services/AudioRecorder.swift",
        "lines": (40, 44),
        "claim": "Omits .allowBluetooth and .allowBluetoothA2DP in session.setCategory(.record, mode: .default)",
        "section": "L-W1 / Section 1.1"
    },
    {
        "id": "Sample 2 (Area 1)",
        "file": "Musaidi/Services/AudioFiles.swift",
        "lines": (109, 150),
        "claim": "AudioPlaybackCoordinator lacks observers for AVAudioSession.interruptionNotification and routeChangeNotification",
        "section": "L-W2 / Section 1.1"
    },
    {
        "id": "Sample 3 (Area 1)",
        "file": "Musaidi/Services/AudioRecorder.swift",
        "lines": (45, 49),
        "claim": "AVAudioRecorder configured with uncompressed 16-bit Linear PCM at 16000.0 Hz mono WAV",
        "section": "L-W3 / Section 1.1"
    },
    {
        "id": "Sample 4 (Area 1)",
        "file": "Sources/MusaidiCore/GeminiClient.swift",
        "lines": (153, 153),
        "claim": "Base64 encodes raw audio into inlineData with audio/wav mimeType",
        "section": "L-W3 / Section 1.1"
    },
    {
        "id": "Sample 5 (Area 1)",
        "file": "Musaidi/Services/AudioRecorder.swift",
        "lines": (59, 65),
        "claim": "30 Hz metering timer mutates @Observable var audioLevel on @MainActor",
        "section": "L-W4 / Section 1.1"
    },
    {
        "id": "Sample 6 (Area 1)",
        "file": "Musaidi/Services/AppStore.swift",
        "lines": (501, 504),
        "claim": "SavedItem does not store audioFilename; queries Capture table for record with matching id",
        "section": "L-W5 / Section 1.3"
    },
    {
        "id": "Sample 7 (Area 1)",
        "file": "Musaidi/Services/AppStore.swift",
        "lines": (591, 595),
        "claim": "acceptContentEdit requires strict guard item.draft == session.baseline, rejecting edit if checklist toggled",
        "section": "L-W6 / Section 1.3"
    },
    {
        "id": "Sample 8 (Area 1)",
        "file": "Musaidi/Services/NotificationService.swift",
        "lines": (29, 33),
        "claim": "Notification requests capped at 60 (requests.count < 60) throwing NotificationError.capacity without cleanup",
        "section": "L-W7 / Section 1.3"
    },
    {
        "id": "Sample 9 (Area 1)",
        "file": "Sources/MusaidiCore/ReminderTimePolicy.swift",
        "lines": (21, 24),
        "claim": "If neither morning nor evening specified, candidate hour evaluates candidate <= capturedAt and prompts clarification",
        "section": "L-W9 / Section 1.3"
    },
    {
        "id": "Sample 10 (Area 2)",
        "file": "Musaidi/Models/Models.swift",
        "lines": (203, 203),
        "claim": "Persistence model SavedItem calls Theme.date(due), violating architectural boundaries",
        "section": "A-W2 / Section 2.2"
    },
    {
        "id": "Sample 11 (Area 2)",
        "file": "Musaidi/Models/Models.swift",
        "lines": (83, 105),
        "claim": "SavedItem contains extractStructuredNotes with 98 lines of regex/Arabic text parsing in persistence model",
        "section": "A-W3 / Section 2.2"
    },
    {
        "id": "Sample 12 (Area 2)",
        "file": "Musaidi/Services/AppStore.swift",
        "lines": (403, 409),
        "claim": "deleteProject performs linear scan of all items (try items()) to nullify project string",
        "section": "A-W7 / Section 2.6"
    },
    {
        "id": "Sample 13 (Area 3)",
        "file": "Musaidi/Views/PendingRow.swift",
        "lines": (28, 30),
        "claim": "Processing state (ProgressView) only rendered in PendingRow below the fold",
        "section": "UX-W1 / Section 3.1"
    },
    {
        "id": "Sample 14 (Area 3)",
        "file": "Musaidi/Views/HomeView.swift",
        "lines": (575, 578),
        "claim": "AudioWaveformVisualizer runs repeatForever animation without checking accessibilityReduceMotion",
        "section": "UX-W2 / Section 3.5"
    },
    {
        "id": "Sample 15 (Area 4)",
        "file": "Musaidi/Views/Theme.swift",
        "lines": (126, 129),
        "claim": "ItemSummary uses Image(systemName: 'chevron.backward'), pointing backwards in Arabic RTL",
        "section": "UI-W1 / Section 4.6"
    },
    {
        "id": "Sample 16 (Area 4)",
        "file": "MusaidiAlarmWidget/MusaidiAlarmWidget.swift",
        "lines": (7, 9),
        "claim": "Widget bundle exports only MusaidiAlarmLiveActivity, lacking standard Home Screen widgets",
        "section": "UI-W4 / Section 4.5"
    }
]

for s in test_samples:
    path = os.path.join(REPO_ROOT, s["file"])
    with open(path, "r", encoding="utf-8") as f:
        src = f.readlines()
    start, end = s["lines"]
    actual = "".join(src[start-1:end]).strip()
    print(f"=== {s['id']}: {s['file']}:{start}-{end} ({s['section']}) ===")
    print(f"Report Claim: {s['claim']}")
    print("Actual Source Code:")
    print("-------------------")
    print(actual)
    print("-------------------\n")

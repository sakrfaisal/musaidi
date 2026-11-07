## 2026-11-07T21:30:00Z

# Explorer 1 Dispatch: Milestone 2 — Audio Recording & Compression (R-04 & R-14)

## Identity & Assignment
- Working directory: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m2_1`
- Role: Audio Recording & Compression Explorer (`teamwork_explorer`)
- Scope: R-04 (Bluetooth Mic Support) & R-14 (AAC/M4A Audio Compression)
- Target files to investigate:
  - `Musaidi/Services/AudioRecorder.swift`
  - `Musaidi/Services/AudioFiles.swift`
  - `Sources/MusaidiCore/GeminiClient.swift`
  - Test files: `MusaidiTests/PersistenceTests.swift`, `Tests/MusaidiCoreTests/`

## Mandatory Documents to Read First
- ORIGINAL_REQUEST path: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md`
- Master Plan: `/Users/sakhr/projects/ai_voice_assistant/PROJECT_REVIEW.md` (§1 Application logic and business workflows, R-04 & R-14)
- Project Scope: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_2/PROJECT.md`

## Investigation Questions & Tasks
1. **R-04 (Bluetooth Mic Support):**
   - Inspect `AudioRecorder.swift:40-44` where `AVAudioSession` category and options are configured.
   - How should `.setCategory(.playAndRecord, options: [.allowBluetooth, .defaultToSpeaker])` (and optionally `.allowBluetoothA2DP`) be configured safely?
   - How does this interact with playback and earcons?
2. **R-14 (AAC/M4A Compression):**
   - Inspect current `AudioRecorder.swift` recording settings dictionary (currently Linear PCM WAV).
   - What exact settings dictionary is needed for MPEG4 AAC (`kAudioFormatMPEG4AAC`) mono, 16 kHz or 32 kHz, 32 kbps or 64 kbps?
   - What file extension should be used (`.m4a`)?
   - Inspect `AudioFiles.swift`: how does it create URLs for recording filenames? Can it support both `.m4a` and backward-compatible `.wav`?
   - Inspect `GeminiClient.swift:103-125` inline audio payload:
     - Currently passes `mimeType: "audio/wav"`.
     - How should MIME type be determined based on file extension (`"audio/m4a"` or `"audio/mp4"` vs `"audio/wav"`)? Does Gemini 2.5/Flash support `"audio/mp4"` or `"audio/m4a"`?
   - Inspect existing tests in `MusaidiTests/PersistenceTests.swift` that simulate dummy audio files (e.g. creating dummy 20KB files). How will changing audio format affect existing tests?
3. Provide concrete code diffs/proposals with exact line numbers and verification commands.

Do NOT modify implementation code directly. Write your complete analysis and findings in `handoff.md` and send a message when done.

# DISPATCH: teamwork_explorer_m1_it2_3 — Remediation Item 3: UI Flicker on Recording Stop

## Mission
Investigate and design the exact fix for the asynchronous UI flicker window on recording stop identified by Reviewer 1:
- Location: `Musaidi/Views/HomeView.swift:544-585` and `Musaidi/Services/AppStore.swift:205-242`
- Issue: When recording stops, `recorder.stop()` synchronously sets `recorder.isRecording = false`, but `processQueue()` sets `isProcessing = true` asynchronously inside an un-awaited `Task { await processQueue() }`. During this dispatch gap, both `store.recorder.isRecording` and `store.isProcessing` are false, causing the hero card to flash back to the idle "سجّل بصوتك" state for 1–2 frames before jumping to "جارٍ فهم التسجيل وترتيبه…".
- Objective: Design a seamless state transition:
  Set `isProcessing = true` (or an explicit transition flag like `isFinishingRecording`) synchronously in `AppStore.finishRecording()` prior to dispatching `processQueue()`, or ensure that `HomeView` and `HeroRecordButtonContent` maintain the thinking/processing state continuously from the instant the user taps stop until the save pipeline completes.

## Mandatory Inputs
- `ORIGINAL_REQUEST.md`: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md`
- Master Plan: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_2/PROJECT.md`
- Reviewer 1 Handoff: `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_reviewer_m1_1_gen2/handoff.md`
- `HomeView.swift`: `/Users/sakhr/projects/ai_voice_assistant/Musaidi/Views/HomeView.swift`
- `AppStore.swift`: `/Users/sakhr/projects/ai_voice_assistant/Musaidi/Services/AppStore.swift`
- `AudioRecorder.swift`: `/Users/sakhr/projects/ai_voice_assistant/Musaidi/Services/AudioRecorder.swift`

## Output Requirements
Write `analysis.md` and `handoff.md` with exact code diff and verification commands.
Notify orchestrator via `send_message`.

## 2026-11-07T19:18:13Z
You are teamwork_explorer_m1_it2_3.
Your working directory is: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m1_it2_3/
Read your assignment in: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m1_it2_3/DISPATCH.md

MANDATORY: Read /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md before starting work.
Also read:
- /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_reviewer_m1_1_gen2/handoff.md
- /Users/sakhr/projects/ai_voice_assistant/Musaidi/Views/HomeView.swift
- /Users/sakhr/projects/ai_voice_assistant/Musaidi/Services/AppStore.swift
- /Users/sakhr/projects/ai_voice_assistant/Musaidi/Services/AudioRecorder.swift

Investigate and formulate the fix for the UI flicker window between recording stop and queue processing so the hero card transitions seamlessly without flashing back to idle.
Write analysis.md and handoff.md in your working directory and notify me with send_message.

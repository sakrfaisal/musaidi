## 2026-11-07T18:32:07Z

راجع هذه الخطة، ونفذ ما تراه صحيحا ومناسب.

الخطة المشار إليها مرفقة أدناه ومحفوظة بالكامل في ملف `PROJECT_REVIEW.md` في مسار المشروع:

# Project review: Musaidi iOS voice assistant

## Executive summary

Musaidi (مساعدي) is an Arabic-first, privacy-focused intelligent voice assistant for iOS. Designed to capture spoken Arabic thoughts, reminders, checklists, and project tasks, the application transcribes and structures user voice recordings using Google's Gemini generative AI models, while providing full offline resilience, deterministic local persistence, and background notification scheduling.

An in-depth, read-only architectural, logical, UX, and UI evaluation was conducted across all 58 Swift source files, targets, asset catalogs, build scripts, and test suites in `/Users/sakhr/projects/ai_voice_assistant`. The review evaluated the codebase across four primary domains:
1. Application logic and business workflows
2. Project architecture, code organization, and structural design
3. User experience (UX) and interaction flows
4. Application design (UI) and visual presentation

### Primary transformation opportunities & Prioritized Roadmap:
- R-01: Fix RTL directional chevron glyph in ItemSummary (`Musaidi/Views/Theme.swift:126-129`)
- R-02: Enforce accessibilityReduceMotion in animations (`Musaidi/Views/HomeView.swift:574, 641`)
- R-03: Integrate in-place "Thinking" state on hero card (`Musaidi/Views/HomeView.swift:483-515`)
- R-04: Fix audio category options for Bluetooth mic input (`Musaidi/Services/AudioRecorder.swift:40-44`)
- R-05: Add interruption & route-change handling to playback (`Musaidi/Services/AudioFiles.swift:109-150`)
- R-06: Decouple SavedItem audio from Capture table (`Musaidi/Models/Models.swift`, `AppStore.swift`)
- R-07: Wrap background processing in background task identifier (`Musaidi/Services/AppStore.swift:104-109`)
- R-08: Decompose AppStore God Object into domain services (`Musaidi/Services/AppStore.swift`)
- R-09: Decompose HomeView.swift into modular component files (`Musaidi/Views/HomeView.swift`)
- R-10: Consolidate duplicated project filter and snooze views (`RemindersView.swift`, `LibraryView.swift`, `ItemRow.swift`)
- R-11: Move extractStructuredNotes to MusaidiCore (`Models.swift:83-181`, `Sources/MusaidiCore/`)
- R-12: Decouple Models.swift from Theme.date (`Musaidi/Models/Models.swift:203, 241`)
- R-13: Adopt native SwiftData @Relationship for projects (`Models.swift`, `AppStore.swift:403-409`)
- R-14: Compress voice audio to AAC/M4A (87.5% reduction) (`AudioRecorder.swift`, `GeminiClient.swift`)
- R-15: Add interactive notification actions and auto-pruning (`NotificationService.swift:15-62`)
- R-16: Resilient checklist reconciliation in acceptContentEdit (`Musaidi/Services/AppStore.swift:591-596`)
- R-17: Add first-launch onboarding sheet and permission priming (`Musaidi/Views/RootView.swift`)
- R-18: Display persistent sticky offline banner (`Musaidi/Views/HomeView.swift`)
- R-19: Adopt Xcode String Catalogs (Localizable.xcstrings)
- R-20: Add Home Screen productivity widget
- R-21: Add audio confirmation earcons for hands-free use
- R-22: Clean up dual test compilation in project generator (`scripts/generate_project.py:33`)

يرجى مراجعة التفاصيل في `PROJECT_REVIEW.md` والبدء بتنفيذ ما تراه صحيحاً ومناسباً بالتدرج وفقاً لأولويات التحسين ومتطلبات قيود بيئة العمل المحددة في `AGENTS.md`.

Follow-up User Directives:
- لا تنسى تسوي فرع منفصل (Make sure to create and work on a separate git branch).

Operational Context:
- Working directory: .agents/teamwork/orchestrator_2/
- Original Request path: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md
- Project root: /Users/sakhr/projects/ai_voice_assistant
- AGENTS.md rules apply (Apple M1 8GB RAM, sequential tests, never run multiple simulators, modest resources).
- Prior orchestrator state: The previous orchestrator was interrupted by a transient quota error. Its completed Survey synthesis and feature inventory are preserved in `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/orchestrator_1/PROJECT.md` and `.agents/teamwork/orchestrator_1/progress.md`. Read and adopt this plan so you can immediately resume from Milestone 1 without repeating the survey phase.
- Ensure work is committed on a dedicated git branch (`feature/musaidi-roadmap-improvements` or separate branch as requested).
- Maintain progress.md, plan.md, and BRIEFING.md in your working directory.
- Report completion when finished so Sentinel can launch the mandatory independent Victory Audit.

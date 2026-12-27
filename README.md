# Musaidi · مساعدي

[![Core checks](https://github.com/sakrfaisal/musaidi/actions/workflows/ci.yml/badge.svg)](https://github.com/sakrfaisal/musaidi/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/sakrfaisal/musaidi?style=flat-square&color=2563eb)](https://github.com/sakrfaisal/musaidi/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-iOS%2017%2B%20%C2%B7%20SwiftUI-f05138?style=flat-square)](README.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-0d9488?style=flat-square)](LICENSE)

Musaidi is an Arabic-first iPhone app that turns voice and text into organized notes, task lists, and reminders. It saves each capture locally, sends it to Gemini for interpretation, and offers a review when a proposal needs clarification.

**مساعدي** تطبيق iPhone بواجهة عربية يحوّل التسجيلات الصوتية والنص إلى ملاحظات وقوائم مهام وتذكيرات. يحفظ الإدخال على الجهاز، ويستخدم Gemini لفهمه، ويعرض النتيجة للمراجعة عند الحاجة.

| Capture · الالتقاط | Review · المراجعة | Reminders · المواعيد |
| --- | --- | --- |
| <img src="docs/screenshots/home.png" width="225" alt="Arabic home screen for voice and text capture"> | <img src="docs/screenshots/review.png" width="225" alt="Arabic review screen with two suggested items"> | <img src="docs/screenshots/reminders.png" width="225" alt="Arabic reminders screen with project filters"> |

Screenshots use sample data from the app's debug preview.

## What's new in 1.4.8 · الجديد في 1.4.8

- **Per-item alert type & smarter clarification.** Gemini now classifies `alertType` (`alarm` vs `notification`) per item without cross-bleeding across grouped captures, while preserving user adjustments during clarification and checklist edits.
- **Reliable recording cancel.** Cancelling either initial capture or voice-edit recording cleanly discards temporary audio and restores any prior draft session.
- **JSON backup restore.** Settings now supports idempotent JSON backup import alongside JSON/Markdown export, restoring projects and scheduling upcoming reminders automatically.
- **Floating capsule navigation & unified design.** A four-tab floating capsule (`الآن / المواعيد / المكتبة / الإعدادات`) with terracotta/peach accent (`Theme.action`), pop-to-root on re-tap, Library restricted to Ideas & Notes, and warm terracotta AlarmKit/Live Activity styling.
- **Non-blocking audio validation & leaner views.** Recording validation runs off the main thread, view bodies avoid redundant draft decodes, and `GeminiClient` reports failover progress across `propose`, `analyze`, and `clarify`.

## Verification · حالة التحقق

- 204 core tests (`swift test`) and 132 iOS integration tests (`xcodebuild test`) pass.
- AlarmKit behavior on a physical device (same-identifier replacement, snooze, ringing, notification-to-alarm conversion) is **not fully verified** yet. Some device checks passed on iOS 26; others are still pending.
- iOS 17–25 runtime behavior is **unverified** because no device with an older OS is available.

## Features

- Capture audio or text and queue processing while offline.
- Review proposed items, assign projects, and adjust dates before saving.
- Browse notes, ideas, and recordings in the library. Refine saved items with voice or text.
- Schedule local notifications and snooze reminders. AlarmKit alarms require iOS 26 or later.

## Architecture

- **SwiftUI and SwiftData** power the Arabic right-to-left interface and local storage.
- **MusaidiCore** handles Gemini requests, response validation, relative dates, and save decisions. The iOS app owns recording, persistence, scheduling, and presentation.
- **AVFoundation, UserNotifications, and AlarmKit** handle audio capture and device alerts. The project has no third-party Swift package dependencies.

## Run locally

Use Xcode with the iOS 26 SDK. The app supports iOS 17 and later, with AlarmKit features available on iOS 26 and later.

1. Copy the configuration template in the project directory.

   ```sh
   cp Musaidi/App/Config.swift.example Musaidi/App/Config.swift
   ```

2. Set `geminiAPIKey` in `Musaidi/App/Config.swift` to your own Gemini API key. That file is ignored by Git.
3. Open `Musaidi.xcodeproj`, choose the `Musaidi` scheme, and select your Apple development team if running on an iPhone.

Run the core tests with `bash scripts/test_core.sh`. The Xcode scheme also includes iOS integration tests.

## Data and API keys

Captures and saved items are stored on the device. Processing sends the capture, timestamp, time zone, and project names to Google Gemini. A build made with a configured key contains that key, so keep your configured builds and IPA files private.

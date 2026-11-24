# Musaidi · مساعدي

Musaidi is an Arabic-first iPhone app that turns voice and text into organized notes, task lists, and reminders. It saves each capture locally, sends it to Gemini for interpretation, and offers a review when a proposal needs clarification.

**مساعدي** تطبيق iPhone بواجهة عربية يحوّل التسجيلات الصوتية والنص إلى ملاحظات وقوائم مهام وتذكيرات. يحفظ الإدخال على الجهاز، ويستخدم Gemini لفهمه، ويعرض النتيجة للمراجعة عند الحاجة.

| Capture · الالتقاط | Review · المراجعة | Reminders · المواعيد |
| --- | --- | --- |
| <img src="docs/screenshots/home.png" width="225" alt="Arabic home screen for voice and text capture"> | <img src="docs/screenshots/review.png" width="225" alt="Arabic review screen with two suggested items"> | <img src="docs/screenshots/reminders.png" width="225" alt="Arabic reminders screen with project filters"> |

Screenshots use sample data from the app's debug preview.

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

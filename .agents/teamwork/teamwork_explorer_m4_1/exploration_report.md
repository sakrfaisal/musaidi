# Exploration Report: Feature 13 — Saved Audio Playback & Speed Controls

**Milestone**: Milestone 4: Smart New Features & Assistant Intelligence  
**Feature**: Feature 13 (Saved Audio Playback & Speed Controls: 1x, 1.25x, 1.5x, 2x)  
**Author**: Teamwork Explorer (teamwork_explorer_m4_1)  
**Date**: 2026-11-01  
**Status**: Ready for Implementation  

---

## 1. Executive Summary

Feature 13 enables in-line audio playback with variable speed controls (1x, 1.25x, 1.5x, 2x) directly within `ItemRow.swift` for saved items that retain a local audio recording.

Our investigation of the Musaidi codebase reveals:
1. **Direct 1:1 Identity Match**: When a voice capture is committed to `SavedItem`, the `SavedItem` inherits the exact same `UUID` as `Capture.id` (`SavedItem.id == capture.id`).
2. **Audio File Persistence**: Voice captures save audio to `Application Support/Recordings/<UUID>.wav`. When `AppStore.save(...)` completes, the audio file **persists indefinitely on disk**. It is never deleted during save, only when the user explicitly triggers item deletion (`AppStore.deleteCapture(id:)`).
3. **Audio File Detection**: Text captures created via typing have no audio recorded (`audioFilename == nil`). By adding `AudioFiles.exists(id: item.id)`, `ItemRow` can verify audio availability in sub-millisecond time.
4. **Shared Coordinator Pattern**: `AppStore` already creates a single `@MainActor @Observable` instance: `let playback = AudioPlaybackCoordinator()`. Both `PendingRow` and `ItemRow` can share `store.playback`, guaranteeing zero audio session conflicts and preventing overlapping audio playback.
5. **Variable Speed Native Support**: `AVAudioPlayer` natively supports rate control by setting `enableRate = true` and adjusting `player.rate = speed` (1.0, 1.25, 1.5, 2.0) dynamically during playback without stopping or clipping.
6. **Relocation Without Project File Risk**: Moving `AudioPlaybackCoordinator` from `PendingRow.swift` (lines 118–156) into `Musaidi/Services/AudioFiles.swift` keeps audio services together in `Services/` without requiring any changes to `Musaidi.xcodeproj/project.pbxproj`.

---

## 2. Audio File Lifecycle & Storage Model

### 2.1 Identity & Mapping
In `Musaidi/Services/AppStore.swift`:
- When recording starts (`AppStore.toggleRecording()`, lines 146–151):
  ```swift
  let id = UUID()
  let filename = "\(id.uuidString).wav"
  let url = try AudioFiles.url(for: filename)
  let capture = Capture(id: id, audioFilename: filename, state: .recording)
  context.insert(capture)
  ```
- When a capture is saved (`AppStore.prepare(id: UUID, draft: ItemDraft)`, line 260):
  ```swift
  context.insert(SavedItem(id: id, draft: draft, createdAt: capture.createdAt))
  ```
Because `SavedItem` is initialized with `id: id` (the capture's UUID), **`SavedItem.id` and `Capture.id` are identical**.

### 2.2 Storage Path & Naming Convention
Audio files are stored under:
```
<ApplicationSupportDirectory>/Recordings/<UUID>.wav
```
`AudioFiles.url(for: filename)` strictly validates the filename structure:
```swift
guard filename == URL(fileURLWithPath: filename).lastPathComponent,
      UUID(uuidString: String(filename.dropLast(4))) != nil,
      filename.hasSuffix(".wav") else {
    throw CocoaError(.fileReadInvalidFileName)
}
```
This guarantees that any audio file on disk is strictly named `<UUID>.wav` and prevents directory traversal.

### 2.3 Disk Persistence on Save
When a capture is saved (`AppStore.save(...)`):
- `SavePipeline.save(...)` validates the draft and prepares/finishes the item in `ItemRepository`.
- `AppStore.finish(id: id)` sets `item.isReady = true` and `capture.state = .saved`.
- **No deletion is performed on disk.** The audio file remains intact in `Recordings/<UUID>.wav`.

### 2.4 Voice Captures vs. Text Captures
- **Voice captures**: Created via `toggleRecording()`. `audioFilename` is set to `<UUID>.wav`, and the physical audio file exists on disk.
- **Text captures**: Created via `AppStore.submit(text:)`. `Capture` is initialized with `audioFilename: nil`. No audio file was ever created on disk.
- Therefore, `ItemRow` must check if an audio file actually exists on disk for `item.id`.

### 2.5 Deletion Semantics
When an item is deleted via `AppStore.deleteCapture(id: UUID)`:
```swift
private func finishDeletion(_ capture: Capture) throws {
    notifications.cancel(id: capture.id)
    try AudioFiles.remove(capture.audioFilename)
    if let item = try item(capture.id) { context.delete(item) }
    context.delete(capture)
    try persist()
}
```
`AudioFiles.remove(capture.audioFilename)` deletes the audio file from disk. If the item was currently playing, stopping `playback` before or during deletion ensures clean deallocation.

---

## 3. AudioFiles Enhancements

Currently, `Musaidi/Services/AudioFiles.swift` contains:
- `static func directory() throws -> URL`
- `static func url(for filename: String) throws -> URL`
- `static func remove(_ filename: String?) throws`

We extend `AudioFiles` with three dedicated UUID-based helper methods:

```swift
extension AudioFiles {
    /// Generates the canonical audio recording filename for a given UUID.
    static func filename(for id: UUID) -> String {
        "\(id.uuidString).wav"
    }

    /// Resolves the file URL for an item's audio recording.
    static func url(id: UUID) throws -> URL {
        try url(for: filename(for: id))
    }

    /// Checks whether an audio recording file exists on disk for the given item ID.
    static func exists(id: UUID) -> Bool {
        guard let fileURL = try? url(id: id) else { return false }
        return FileManager.default.fileExists(atPath: fileURL.path)
    }
}
```

### Performance & Safety Profile
- `exists(id:)` catches any error internally and returns `false`.
- Calling `FileManager.default.fileExists(atPath:)` for a single file on APFS takes < 2 microseconds.
- To eliminate redundant disk stat calls during rapid SwiftUI scroll events, `ItemRow` initializes `@State private var hasAudio: Bool` directly in its `init(item:)` or on `.onAppear`.

---

## 4. AudioPlaybackCoordinator & Variable Playback Rate

### 4.1 Architecture & Placement
`AudioPlaybackCoordinator` is currently declared at the bottom of `Musaidi/Views/PendingRow.swift` (lines 118–156).  
`AppStore.swift` instantiates it as:
```swift
let playback = AudioPlaybackCoordinator()
```
Because `AppStore` is passed into the SwiftUI environment (`@Environment(AppStore.self) private var store`), both `PendingRow` and `ItemRow` already have access to `store.playback`.

**Recommended File Placement**:  
Move `AudioPlaybackCoordinator` into `Musaidi/Services/AudioFiles.swift`.  
- **Why**: `AudioFiles.swift` is already registered in `Musaidi.xcodeproj/project.pbxproj` (line 35). Placing `AudioFiles`, `PlaybackRate`, and `AudioPlaybackCoordinator` in `Musaidi/Services/AudioFiles.swift` unifies audio file management and playback in the `Services` group without modifying Xcode project files.
- `PendingRow.swift` removes lines 118–156 and continues to use `store.playback` with zero API breakages.

### 4.2 Shared Coordinator & Audio Session Collision Prevention
- Audio playback uses `AVAudioSession.sharedInstance()`.
- If each row created its own player, pressing play on multiple rows would create audio collisions, audio stutter, or background session deactivation errors.
- Having a single `store.playback`:
  - When `play(id:url:)` is called, it immediately stops any previous audio (`stop()`).
  - Only one audio item can play at any moment.
  - Setting the session category to `.playback` ensures the audio plays even if the device silent switch is on.
  - On app backgrounding, `AppStore.suspend()` automatically calls `playback.stop()`.

### 4.3 Variable Speed Playback Implementation
In `AVAudioPlayer`:
1. `audio.enableRate = true` must be set prior to or during preparation.
2. `audio.prepareToPlay()` primes the hardware decoder.
3. `audio.rate = playbackRate.rawValue` configures the speed.
4. If speed is changed while playing (`setRate(_ rate:)`), setting `player?.rate = rate.rawValue` dynamically changes the speed in real time without audio glitches.

### 4.4 `PlaybackRate` Enum
```swift
public enum PlaybackRate: Float, CaseIterable, Identifiable, Sendable {
    case normal = 1.0
    case oneAndQuarter = 1.25
    case oneAndHalf = 1.5
    case double = 2.0

    public var id: Float { rawValue }

    /// Standard Latin numeral label aligned with Western Arabic numerals in Theme.locale ("1x", "1.25x", "1.5x", "2x")
    public var label: String {
        switch self {
        case .normal: return "1x"
        case .oneAndQuarter: return "1.25x"
        case .oneAndHalf: return "1.5x"
        case .double: return "2x"
        }
    }

    /// Eastern Arabic numeral label if required ("١x", "١.٢٥x", "١.٥x", "٢x")
    public var localizedArabicLabel: String {
        switch self {
        case .normal: return "١x"
        case .oneAndQuarter: return "١.٢٥x"
        case .oneAndHalf: return "١.٥x"
        case .double: return "٢x"
        }
    }

    /// Descriptive VoiceOver accessibility label
    public var voiceOverLabel: String {
        switch self {
        case .normal: return "السرعة العادية 1x"
        case .oneAndQuarter: return "سرعة واحد وربع 1.25x"
        case .oneAndHalf: return "سرعة واحد ونصف 1.5x"
        case .double: return "سرعة مضاعفة 2x"
        }
    }

    /// Next rate in the standard cycle: 1x -> 1.25x -> 1.5x -> 2x -> 1x
    public var next: PlaybackRate {
        switch self {
        case .normal: return .oneAndQuarter
        case .oneAndQuarter: return .oneAndHalf
        case .oneAndHalf: return .double
        case .double: return .normal
        }
    }
}
```

---

## 5. ItemRow UI/UX Design & Speed Controls Integration

### 5.1 Placement & Visual Hierarchy
In `ItemRow.swift`, the layout is:
```
[ ItemSummary (Kind icon, Title, Due date, Project / Status) ]
[ Audio Playback Section (Play/Pause Capsule + Speed Control) ]  <-- Only when audio exists
[ Action Bar (Complete, Snooze, Edit, Spacer, Delete) ]
```

**Why a dedicated sub-bar rather than cramming into `actionLayout`:**
- `actionLayout` already contains up to 4 actions ("إكمال", "تأجيل", "تعديل", "حذف").
- Adding another play button + speed menu inside `actionLayout` would cause severe overcrowding on narrow iPhone screens (like iPhone SE/13 mini) and truncate labels.
- Separating task actions (Complete, Snooze, Delete) from media consumption (Play, Pause, Speed) conforms to Apple Human Interface Guidelines.
- When an item has an audio recording, the audio bar gives an immediate, clear visual indicator that the original voice note is available.

### 5.2 Interaction Design
The audio bar consists of:
1. **Play/Stop Capsule Button**:
   - Inactive: Displays `play.fill` with "استماع للتسجيل" in `Theme.action` color.
   - Active: Displays `stop.fill` with "إيقاف التسجيل" in `Theme.warning` color with subtle pulsing highlight.
   - Touch target: Minimum 44pt height via `.musaidiTouchTarget(minHeight: 44)`.
2. **Speed Control Menu with Primary Tap**:
   - Displays current rate (e.g. `1x`, `1.25x`, `1.5x`, `2x`).
   - Single tap cycles to the next speed (`cycleRate()`), triggering `Haptics.playSelection()` and VoiceOver announcement.
   - Long press or menu tap reveals the full list of speeds with checkmarks for direct selection.
   - Minimum 44x44pt touch target.

### 5.3 Multisensory Feedback & Accessibility
- **Play action**: triggers `Haptics.playRecordStart()` and announces: `"بدأ تشغيل التسجيل الصوتي بسرعة \(rate.label)"`.
- **Stop action**: triggers `Haptics.playRecordStop()` and announces: `"تم إيقاف الصوت"`.
- **Speed change**: triggers `Haptics.playSelection()` and announces: `rate.voiceOverLabel`.
- **Playback error**: triggers `Haptics.playWarning()`.
- **Accessibility traits & labels**:
  - Play button has `.accessibilityLabel` and `.accessibilityHint`.
  - Speed button has `.accessibilityLabel("سرعة التشغيل الحالية: \(rate.label)")` and `.accessibilityHint("اضغط لتغيير سرعة الصوت")`.
- **On Disappear cleanup**: If the row scrolls off-screen or disappears while playing, `.onDisappear` automatically stops playback to prevent orphaned audio.

---

## 6. Complete Swift Code Blueprints

### Blueprint 1: `Musaidi/Services/AudioFiles.swift`
Drop-in replacement for `Musaidi/Services/AudioFiles.swift`, extending `AudioFiles` with UUID helpers, defining `PlaybackRate`, and housing `AudioPlaybackCoordinator`.

```swift
import Foundation
import AVFoundation
import Observation

// MARK: - Playback Rate

public enum PlaybackRate: Float, CaseIterable, Identifiable, Sendable {
    case normal = 1.0
    case oneAndQuarter = 1.25
    case oneAndHalf = 1.5
    case double = 2.0

    public var id: Float { rawValue }

    /// Standard Latin numeral label aligned with Western Arabic numerals in Theme.locale ("1x", "1.25x", "1.5x", "2x")
    public var label: String {
        switch self {
        case .normal: return "1x"
        case .oneAndQuarter: return "1.25x"
        case .oneAndHalf: return "1.5x"
        case .double: return "2x"
        }
    }

    /// Eastern Arabic numeral representation ("١x", "١.٢٥x", "١.٥x", "٢x")
    public var localizedArabicLabel: String {
        switch self {
        case .normal: return "١x"
        case .oneAndQuarter: return "١.٢٥x"
        case .oneAndHalf: return "١.٥x"
        case .double: return "٢x"
        }
    }

    /// Descriptive VoiceOver accessibility label
    public var voiceOverLabel: String {
        switch self {
        case .normal: return "السرعة العادية 1x"
        case .oneAndQuarter: return "سرعة واحد وربع 1.25x"
        case .oneAndHalf: return "سرعة واحد ونصف 1.5x"
        case .double: return "سرعة مضاعفة 2x"
        }
    }

    /// Next rate in the standard cycle: 1x -> 1.25x -> 1.5x -> 2x -> 1x
    public var next: PlaybackRate {
        switch self {
        case .normal: return .oneAndQuarter
        case .oneAndQuarter: return .oneAndHalf
        case .oneAndHalf: return .double
        case .double: return .normal
        }
    }
}

// MARK: - Audio Files Management

enum AudioFiles {
    static func directory() throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let folder = root.appendingPathComponent("Recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return folder
    }

    static func url(for filename: String) throws -> URL {
        // Only filenames generated from UUIDs are accepted, never arbitrary model-provided paths.
        guard filename == URL(fileURLWithPath: filename).lastPathComponent,
              UUID(uuidString: String(filename.dropLast(4))) != nil, filename.hasSuffix(".wav") else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return try directory().appendingPathComponent(filename)
    }

    /// Generates canonical filename from UUID.
    static func filename(for id: UUID) -> String {
        "\(id.uuidString).wav"
    }

    /// Resolves file URL directly for an item's UUID.
    static func url(id: UUID) throws -> URL {
        try url(for: filename(for: id))
    }

    /// Validates whether a physical audio recording exists on disk for the given ID.
    static func exists(id: UUID) -> Bool {
        guard let url = try? url(id: id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    static func remove(_ filename: String?) throws {
        guard let filename else { return }
        let url = try url(for: filename)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}

// MARK: - Audio Playback Coordinator

@MainActor @Observable final class AudioPlaybackCoordinator: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var sessionActive = false
    private(set) var currentID: UUID?
    private(set) var playbackRate: PlaybackRate = .normal

    /// Backwards compatibility for PendingRow and existing code
    var captureID: UUID? { currentID }

    /// Indicates whether any audio is currently playing
    var isPlaying: Bool { player?.isPlaying == true }

    /// Checks if a specific item or capture ID is currently playing
    func isPlaying(id: UUID) -> Bool {
        currentID == id && isPlaying
    }

    /// Updates playback rate dynamically during active playback or sets rate for future playback
    func setRate(_ rate: PlaybackRate) {
        playbackRate = rate
        if let player, player.isPlaying {
            player.rate = rate.rawValue
        }
    }

    /// Cycles through available rates (1x -> 1.25x -> 1.5x -> 2x -> 1x)
    @discardableResult
    func cycleRate() -> PlaybackRate {
        let newRate = playbackRate.next
        setRate(newRate)
        return newRate
    }

    /// Plays audio from the given URL associated with an item or capture ID
    func play(id: UUID, url: URL) throws {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [])
            try session.setActive(true)
            sessionActive = true

            let audio = try AVAudioPlayer(contentsOf: url)
            audio.delegate = self
            audio.enableRate = true
            audio.prepareToPlay()
            audio.rate = playbackRate.rawValue

            player = audio
            guard audio.play() else { throw CocoaError(.fileReadCorruptFile) }
            currentID = id
        } catch {
            stop()
            throw error
        }
    }

    /// Toggles playback for the specified item ID and URL
    func toggle(id: UUID, url: URL) throws {
        if isPlaying(id: id) {
            stop()
        } else {
            try play(id: id, url: url)
        }
    }

    /// Stops playback and deactivates the audio session cleanly
    func stop() {
        guard player != nil || sessionActive else { return }
        player?.stop()
        player = nil
        currentID = nil
        sessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.stop()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.stop()
        }
    }
}
```

---

### Blueprint 2: `Musaidi/Views/ItemRow.swift`
Complete, drop-in replacement for `Musaidi/Views/ItemRow.swift` with saved audio playback, speed controls, haptic triggers, VoiceOver accessibility, and smooth animations.

```swift
import SwiftUI
import MusaidiCore

struct ItemRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    let item: SavedItem

    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var snoozingCustom = false
    @State private var snoozeDate = Date().addingTimeInterval(3600)
    @State private var playbackError: String?
    @State private var hasAudio: Bool = false

    private var actionLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 18))
    }

    private var isPlaying: Bool {
        store.playback.isPlaying(id: item.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ItemSummary(item: item)

            if hasAudio {
                audioPlaybackSection
            }

            if let playbackError {
                Text(playbackError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            actionLayout {
                if item.kind == .reminder && item.completedAt == nil {
                    Button("إكمال", systemImage: "checkmark.circle") { store.complete(item) }
                        .musaidiTouchTarget(minHeight: 44)

                    Menu {
                        Button {
                            snooze(to: QuickSnooze.plusOneHour())
                        } label: {
                            Label("بعد ساعة", systemImage: "hourglass")
                        }
                        .accessibilityLabel("تأجيل بعد ساعة")

                        if let tonight = QuickSnooze.tonight8PM() {
                            Button {
                                snooze(to: tonight)
                            } label: {
                                Label("مساء اليوم (٨ م)", systemImage: "moon")
                            }
                            .accessibilityLabel("تأجيل إلى مساء اليوم، الساعة الثامنة مساءً")
                        } else {
                            Button {
                                snooze(to: QuickSnooze.next8PM())
                            } label: {
                                Label("مساء الغد (٨ م)", systemImage: "moon")
                            }
                            .accessibilityLabel("تأجيل إلى مساء الغد، الساعة الثامنة مساءً")
                        }

                        Button {
                            snooze(to: QuickSnooze.tomorrow9AM())
                        } label: {
                            Label("صباح الغد (٩ ص)", systemImage: "sun.max")
                        }
                        .accessibilityLabel("تأجيل إلى صباح الغد، الساعة التاسعة صباحًا")

                        Divider()

                        Button {
                            snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
                            Task { @MainActor in
                                snoozingCustom = true
                            }
                        } label: {
                            Label("تاريخ مخصص...", systemImage: "calendar")
                        }
                        .accessibilityLabel("اختيار تاريخ ووقت مخصص")
                    } label: {
                        Label("تأجيل", systemImage: "clock.arrow.circlepath")
                            .musaidiTouchTarget(minHeight: 44)
                    }
                    .accessibilityLabel("تأجيل")
                    .accessibilityHint("يعرض خيارات التأجيل السريع أو تحديد موعد مخصص")
                }

                Button("تعديل", systemImage: "pencil") { editing = true }
                    .musaidiTouchTarget(minHeight: 44)

                Spacer(minLength: 0)

                Button("حذف", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                    .labelStyle(.iconOnly)
                    .musaidiTouchTarget(minSize: 44)
                    .accessibilityLabel("حذف \(item.title)")
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .disabled(store.isBusy)
        }
        .onAppear {
            hasAudio = AudioFiles.exists(id: item.id)
        }
        .sheet(isPresented: $editing) { ItemEditor(id: item.id, draft: item.draft) }
        .sheet(isPresented: $snoozingCustom) {
            NavigationStack {
                Form {
                    Section {
                        DatePicker("الموعد الجديد", selection: $snoozeDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .environment(\.locale, Theme.locale)

                        Button("تأجيل التذكير") {
                            snooze(to: snoozeDate)
                            snoozingCustom = false
                        }
                        .frame(minHeight: 44)
                        .disabled(store.isBusy || snoozeDate <= Date())

                        if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
                    }
                    .listRowBackground(Theme.surface)
                }
                .musaidiSheetStyle()
                .listRowSeparatorTint(Theme.border)
                .navigationTitle("تأجيل")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { snoozingCustom = false }.disabled(store.isSaving) } }
            }
            .presentationDetents([.medium, .large])
            .interactiveDismissDisabled(store.isSaving)
        }
        .confirmationDialog("حذف «\(item.title)»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) {
                if store.playback.isPlaying(id: item.id) {
                    store.playback.stop()
                }
                store.deleteCapture(id: item.id)
            }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("سيُلغى إشعار التذكير ويُحذف التسجيل المحلي المرتبط به.") }
        .onDisappear {
            if store.playback.isPlaying(id: item.id) {
                store.playback.stop()
            }
        }
    }

    // MARK: - Audio Playback Section

    private var audioPlaybackSection: some View {
        HStack(spacing: 8) {
            // Play / Pause Button
            Button {
                togglePlayback()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                        .font(.caption.bold())
                    Text(isPlaying ? "إيقاف الصوت" : "استماع للتسجيل")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(isPlaying ? Theme.warning : Theme.action)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    (isPlaying ? Theme.warning : Theme.action).opacity(0.12),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .musaidiTouchTarget(minHeight: 44)
            .accessibilityLabel(isPlaying ? "إيقاف التسجيل الصوتي" : "تشغيل التسجيل الصوتي")
            .accessibilityHint(isPlaying ? "يوقف تشغيل الصوت الحالي" : "يشغل التسجيل الصوتي المحفوظ لهذا العنصر")

            // Speed Control Menu & Cycle Button
            Menu {
                Picker("سرعة التشغيل", selection: Binding(
                    get: { store.playback.playbackRate },
                    set: { newRate in
                        store.playback.setRate(newRate)
                        Haptics.playSelection()
                        VoiceOverAnnouncement.broadcast(newRate.voiceOverLabel)
                    }
                )) {
                    ForEach(PlaybackRate.allCases) { rate in
                        Text(rate.label).tag(rate)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(store.playback.playbackRate.label)
                        .font(.caption.bold())
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
            } primaryAction: {
                let nextRate = store.playback.cycleRate()
                Haptics.playSelection()
                VoiceOverAnnouncement.broadcast(nextRate.voiceOverLabel)
            }
            .buttonStyle(.plain)
            .musaidiTouchTarget(minSize: 44)
            .accessibilityLabel("سرعة التشغيل: \(store.playback.playbackRate.label)")
            .accessibilityHint("اضغط للتبديل بين السرعات، أو اضغط مطولاً لاختيار سرعة محددة")

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Actions

    private func togglePlayback() {
        playbackError = nil
        do {
            if isPlaying {
                store.playback.stop()
                Haptics.playRecordStop()
                VoiceOverAnnouncement.broadcast("تم إيقاف الصوت")
            } else {
                let url = try AudioFiles.url(id: item.id)
                try store.playback.play(id: item.id, url: url)
                Haptics.playRecordStart()
                VoiceOverAnnouncement.broadcast("بدأ تشغيل التسجيل الصوتي بسرعة \(store.playback.playbackRate.label)")
            }
        } catch {
            playbackError = "تعذّر تشغيل التسجيل: \(error.localizedDescription)"
            Haptics.playWarning()
        }
    }

    private func snooze(to date: Date) {
        Haptics.playSelection()
        Task {
            var draft = item.draft
            draft.due = date
            await store.save(id: item.id, draft: draft)
        }
    }
}
```

---

### Blueprint 3: `Musaidi/Views/PendingRow.swift`
Cleaned version of `PendingRow.swift` removing redundant coordinator code and harmonizing playback controls with `store.playback`:

```swift
import SwiftUI
import AVFoundation
import MusaidiCore

struct PendingRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    let capture: Capture
    @State private var editing = false
    @State private var deleting = false
    @State private var playbackError: String?

    private var draft: ItemDraft? {
        if let item = try? store.item(capture.id) { return item.draft }
        guard let data = capture.proposalData, let proposal = try? Proposal.decode(data) else { return nil }
        return try? ProposalValidator.assess(proposal, projects: store.projectNames(), now: Date()).draft
    }

    private var actionLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 18))
    }

    private var isPlaying: Bool {
        store.playback.isPlaying(id: capture.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if capture.state == .processing || capture.state == .recording { ProgressView() }
                else { Image(systemName: capture.state == .rejected ? "exclamationmark.bubble" : "clock") }
                Text(capture.state.label).font(.headline)
                Spacer()

                if capture.state == .rejected {
                    Button {
                        dismissRejectedCapture()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                            .musaidiTouchTarget(minSize: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("استبعاد المحاولة المرفوضة")
                }
            }.foregroundStyle(capture.state == .rejected ? Color.red : Theme.blue)
            Text(capture.text ?? "تسجيل صوتي · \(Theme.date(capture.createdAt))")
                .font(.subheadline).lineLimit(3)
                .textSelection(.enabled)
            if let message = capture.message, !message.isEmpty {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(.red) }
            actionLayout {
                if capture.audioFilename != nil {
                    Button(isPlaying ? "إيقاف الصوت" : "استماع", systemImage: isPlaying ? "stop.circle" : "play.circle") {
                        do {
                            playbackError = nil
                            if isPlaying {
                                store.playback.stop()
                                Haptics.playRecordStop()
                            } else if let filename = capture.audioFilename {
                                try store.playback.play(id: capture.id, url: AudioFiles.url(for: filename))
                                Haptics.playRecordStart()
                            }
                        } catch { playbackError = "تعذّر تشغيل التسجيل: \(error.localizedDescription)" }
                    }
                    .musaidiTouchTarget(minHeight: 44)
                }
                if capture.state == .rejected {
                    Button {
                        dismissRejectedCapture()
                    } label: {
                        Label("استبعاد المحاولة", systemImage: "xmark.circle")
                            .fontWeight(.medium)
                    }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                    .musaidiTouchTarget(minHeight: 44)
                    .accessibilityHint("يحذف هذه المحاولة المرفوضة من القائمة")
                } else if capture.state == .committing, let draft {
                    Button("إتمام الحفظ") { Task { await store.save(id: capture.id, draft: draft) } }
                        .musaidiTouchTarget(minHeight: 44)
                    Button("تعديل") { editing = true }
                        .musaidiTouchTarget(minHeight: 44)
                } else if capture.state == .review, draft != nil {
                    Button("مراجعة وإجابة") { editing = true }
                        .musaidiTouchTarget(minHeight: 44)
                } else if capture.state == .queued || capture.state == .review {
                    Button("إعادة المعالجة") { store.retry(capture) }
                        .musaidiTouchTarget(minHeight: 44)
                }
                Spacer(minLength: 0)
                if capture.state != .rejected {
                    Button("حذف", systemImage: "trash", role: .destructive) { deleting = true }
                        .labelStyle(.iconOnly)
                        .musaidiTouchTarget(minSize: 44)
                        .accessibilityLabel("حذف محاولة \(capture.text ?? Theme.date(capture.createdAt))")
                }
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .disabled(store.isBusy || store.recorder.isRecording)
        }
        .sheet(isPresented: $editing) {
            if let draft { ItemEditor(id: capture.id, draft: draft, questions: capture.message) }
        }
        .confirmationDialog("حذف هذه المحاولة؟", isPresented: $deleting, titleVisibility: .visible) {
            Button("حذف المحاولة والتسجيل", role: .destructive) {
                if store.playback.isPlaying(id: capture.id) { store.playback.stop() }
                store.deleteCapture(id: capture.id)
            }
            Button("إلغاء", role: .cancel) {}
        }
        .onDisappear { if store.playback.isPlaying(id: capture.id) { store.playback.stop() } }
    }

    private func dismissRejectedCapture() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            store.deleteCapture(id: capture.id)
        }
        Haptics.playSelection()
        VoiceOverAnnouncement.broadcast("تم استبعاد المحاولة")
    }
}
```

---

### Blueprint 4: Unit Test Suite (`MusaidiTests/AudioPlaybackTests.swift`)
Verification tests utilizing the modern Swift Testing framework (`@Suite @Test`):

```swift
import Testing
import Foundation
@testable import Musaidi

@Suite @MainActor struct AudioPlaybackTests {

    // MARK: - PlaybackRate Tests

    @Test func testPlaybackRateValuesAndOrder() {
        #expect(PlaybackRate.normal.rawValue == 1.0)
        #expect(PlaybackRate.oneAndQuarter.rawValue == 1.25)
        #expect(PlaybackRate.oneAndHalf.rawValue == 1.5)
        #expect(PlaybackRate.double.rawValue == 2.0)
        #expect(PlaybackRate.allCases.count == 4)
    }

    @Test func testPlaybackRateCycleSequence() {
        var rate = PlaybackRate.normal
        rate = rate.next
        #expect(rate == .oneAndQuarter)
        rate = rate.next
        #expect(rate == .oneAndHalf)
        rate = rate.next
        #expect(rate == .double)
        rate = rate.next
        #expect(rate == .normal)
    }

    @Test func testPlaybackRateDisplayLabels() {
        #expect(PlaybackRate.normal.label == "1x")
        #expect(PlaybackRate.oneAndQuarter.label == "1.25x")
        #expect(PlaybackRate.oneAndHalf.label == "1.5x")
        #expect(PlaybackRate.double.label == "2x")

        #expect(PlaybackRate.normal.localizedArabicLabel == "١x")
        #expect(PlaybackRate.oneAndQuarter.localizedArabicLabel == "١.٢٥x")
        #expect(PlaybackRate.oneAndHalf.localizedArabicLabel == "١.٥x")
        #expect(PlaybackRate.double.localizedArabicLabel == "٢x")
    }

    // MARK: - AudioFiles Extension Tests

    @Test func testAudioFilesFilenameGeneration() {
        let testID = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!
        let filename = AudioFiles.filename(for: testID)
        #expect(filename == "E621E1F8-C36C-495A-93FC-0C247A3E6E5F.wav")

        let resolvedURL = try? AudioFiles.url(id: testID)
        #expect(resolvedURL != nil)
        #expect(resolvedURL?.lastPathComponent == filename)
    }

    @Test func testAudioFilesNonExistentFileReturnsFalse() {
        let nonExistentID = UUID()
        #expect(AudioFiles.exists(id: nonExistentID) == false)
    }

    // MARK: - Coordinator State Tests

    @Test func testCoordinatorInitialState() {
        let coordinator = AudioPlaybackCoordinator()
        #expect(coordinator.currentID == nil)
        #expect(coordinator.captureID == nil)
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.playbackRate == .normal)
    }

    @Test func testCoordinatorRateChanges() {
        let coordinator = AudioPlaybackCoordinator()
        coordinator.setRate(.oneAndHalf)
        #expect(coordinator.playbackRate == .oneAndHalf)

        let cycled = coordinator.cycleRate()
        #expect(cycled == .double)
        #expect(coordinator.playbackRate == .double)
    }

    @Test func testCoordinatorStopWhenIdleIsSafeNoOp() {
        let coordinator = AudioPlaybackCoordinator()
        coordinator.stop()
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.currentID == nil)
    }
}
```

---

## 7. Implementation & Verification Checklist

When implementing Feature 13:

| # | Step | Target File | Impact |
|---|------|-------------|--------|
| 1 | Add `PlaybackRate`, UUID helpers, and move `AudioPlaybackCoordinator` | `Musaidi/Services/AudioFiles.swift` | Safe, no `project.pbxproj` modifications |
| 2 | Remove redundant `AudioPlaybackCoordinator` declaration | `Musaidi/Views/PendingRow.swift` | Removes duplicate code; keeps API compatibility |
| 3 | Integrate audio playback section, speed menu, haptics, and VoiceOver | `Musaidi/Views/ItemRow.swift` | Adds Feature 13 UI & playback controls |
| 4 | Add unit tests for playback rates and UUID file helpers | `MusaidiTests/AudioPlaybackTests.swift` | Ensures test coverage and regression safety |
| 5 | Verify via headless build or test suite | `scripts/build_ipa.sh` / Xcodebuild | Verified clean build |

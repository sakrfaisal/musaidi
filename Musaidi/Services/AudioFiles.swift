import Foundation
import AVFoundation
import Observation

// MARK: - Playback Rate

public enum PlaybackRate: Float, CaseIterable, Identifiable, CustomStringConvertible, Sendable {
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

    public var description: String { label }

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
    static func validateRecording(at url: URL) throws {
        do {
            let file = try AVAudioFile(forReading: url)
            let format = file.processingFormat
            guard format.sampleRate > 0, Double(file.length) / format.sampleRate >= 0.5,
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else {
                throw RecordingReadError()
            }
            var decoded: AVAudioFramePosition = 0
            while decoded < file.length {
                let count = AVAudioFrameCount(min(file.length - decoded, Int64(buffer.frameCapacity)))
                try file.read(into: buffer, frameCount: count)
                guard buffer.frameLength > 0 else { break }
                decoded += Int64(buffer.frameLength)
            }
            guard Double(decoded) / format.sampleRate >= 0.5 else { throw RecordingReadError() }
        } catch {
            throw RecordingReadError()
        }
    }

    private struct RecordingReadError: LocalizedError {
        var errorDescription: String? { "تعذّرت قراءة تسجيل مدته نصف ثانية على الأقل. جرّب تسجيل جملة جديدة." }
    }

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
              (filename.hasSuffix(".m4a") || filename.hasSuffix(".wav")),
              UUID(uuidString: String(filename.dropLast(4))) != nil else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return try directory().appendingPathComponent(filename)
    }

    /// Generates the canonical audio recording filename for a given UUID (.m4a).
    static func filename(for id: UUID) -> String {
        "\(id.uuidString).m4a"
    }

    /// Resolves file URL directly for an item's UUID.
    /// Checks for modern .m4a first, falling back to legacy .wav if it exists on disk.
    static func url(id: UUID) throws -> URL {
        let m4aURL = try url(for: "\(id.uuidString).m4a")
        if FileManager.default.fileExists(atPath: m4aURL.path) {
            return m4aURL
        }
        let wavURL = try url(for: "\(id.uuidString).wav")
        if FileManager.default.fileExists(atPath: wavURL.path) {
            return wavURL
        }
        return m4aURL
    }

    /// Overload matching `url(for id: UUID)`
    static func url(for id: UUID) throws -> URL {
        try url(id: id)
    }

    /// Checks whether an audio recording file exists on disk for the given item ID.
    static func exists(id: UUID) -> Bool {
        guard let url = try? url(id: id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    static func remove(_ filename: String?) throws {
        guard let filename else { return }
        let url = try url(for: filename)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    static func duration(of url: URL) -> TimeInterval? {
        guard let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate > 0 else { return nil }
        return Double(file.length) / file.processingFormat.sampleRate
    }
}

// MARK: - Audio Playback Coordinator

@MainActor @Observable final class AudioPlaybackCoordinator: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var sessionActive = false
    private(set) var currentID: UUID?
    private(set) var playbackRate: PlaybackRate = .normal
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var isPaused: Bool = false
    private(set) var isPlaying: Bool = false
    @ObservationIgnored private var progressTask: Task<Void, Never>?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var routeChangeObserver: NSObjectProtocol?

    /// Backwards compatibility for PendingRow and existing code
    var captureID: UUID? { currentID }

    deinit {
        progressTask?.cancel()
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }
    }

    /// Checks if a specific item or capture ID is currently playing
    func isPlaying(id: UUID) -> Bool {
        currentID == id && isPlaying
    }

    /// Checks if a specific item or capture ID is active (playing or paused)
    func isActive(id: UUID) -> Bool {
        currentID == id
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
            duration = audio.duration
            currentTime = 0
            isPaused = false
            isPlaying = true
            setupObservers()
            startProgressUpdates()
        } catch {
            stop()
            throw error
        }
    }

    /// Pauses active playback without releasing the audio session
    func pause() {
        guard let player, player.isPlaying else { return }
        player.pause()
        currentTime = player.currentTime
        isPaused = true
        isPlaying = false
        progressTask?.cancel()
        progressTask = nil
    }

    /// Resumes previously paused playback
    func resume() {
        guard let player, isPaused else { return }
        player.rate = playbackRate.rawValue
        guard player.play() else { return }
        isPaused = false
        isPlaying = true
        startProgressUpdates()
    }

    /// Seeks to a specific playback timestamp in seconds
    func seek(to time: TimeInterval) {
        guard let player else { return }
        let clamped = min(max(0, time), max(0, player.duration))
        player.currentTime = clamped
        currentTime = clamped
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
        isPlaying = false
        progressTask?.cancel()
        progressTask = nil
        removeObservers()
        guard player != nil || sessionActive else { return }
        player?.stop()
        player = nil
        currentID = nil
        currentTime = 0
        duration = 0
        isPaused = false
        sessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startProgressUpdates() {
        progressTask?.cancel()
        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, let player = self.player, player.isPlaying else { break }
                self.currentTime = player.currentTime
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    // MARK: - Observer Management

    private func setupObservers() {
        removeObservers()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.handleInterruption(notification)
            }
        }
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.handleRouteChange(notification)
            }
        }
    }

    private func removeObservers() {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
            self.routeChangeObserver = nil
        }
    }

    // MARK: - Interruption & Route Change Handlers

    func handleInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        if type == .began {
            stop()
        }
    }

    func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
        if reason == .oldDeviceUnavailable {
            stop()
        }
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

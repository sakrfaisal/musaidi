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

    /// Generates the canonical audio recording filename for a given UUID.
    static func filename(for id: UUID) -> String {
        "\(id.uuidString).wav"
    }

    /// Resolves file URL directly for an item's UUID.
    static func url(id: UUID) throws -> URL {
        try url(for: filename(for: id))
    }

    /// Overload matching `url(for id: UUID)`
    static func url(for id: UUID) throws -> URL {
        try url(for: filename(for: id))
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

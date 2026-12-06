import AVFoundation
import Observation

// MARK: - Audio Meter Normalizer

public enum AudioMeterNormalizer {
    public static let minDecibels: Float = -50.0
    public static let maxDecibels: Float = 0.0
    public static let attackAlpha: Float = 0.50
    public static let decayAlpha: Float = 0.15
    public static let silenceFloor: Float = 0.005

    public static func normalize(power: Float, previous: Float) -> Float {
        guard !power.isNaN && !power.isInfinite else { return 0.0 }
        let clamped = max(minDecibels, min(maxDecibels, power))
        let target = (clamped - minDecibels) / (maxDecibels - minDecibels)
        let alpha = target > previous ? attackAlpha : decayAlpha
        var level = (previous * (1.0 - alpha)) + (target * alpha)
        if level < silenceFloor {
            level = 0.0
        }
        return min(1.0, max(0.0, level))
    }
}

// MARK: - Audio Recorder Service

enum RecordingEnd {
    case submitted, durationLimit, interrupted, failed, cancelled

    var shouldSend: Bool { self == .submitted || self == .durationLimit }
}

@MainActor @Observable final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var interruptionObserver: NSObjectProtocol?
    private(set) var isRecording = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var audioLevel: Float = 0.0
    private var timer: Timer?
    private var didWarnApproachingLimit = false
    var onFinish: ((RecordingEnd) -> Void)?

    func permission() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func start(url: URL) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker])
        try session.setActive(true)
        do {
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 32_000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            let audio = try AVAudioRecorder(url: url, settings: settings)
            audio.delegate = self
            audio.isMeteringEnabled = true
            guard audio.prepareToRecord(), audio.record(forDuration: 120) else { throw CocoaError(.fileWriteUnknown) }
            recorder = audio
            isRecording = true
            elapsed = 0
            audioLevel = 0.0
            didWarnApproachingLimit = false

            let tickTimer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.tickMetering()
                }
            }
            RunLoop.main.add(tickTimer, forMode: .common)
            self.timer = tickTimer

            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
            ) { [weak self] notification in
                guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      type == AVAudioSession.InterruptionType.began.rawValue else { return }
                MainActor.assumeIsolated { self?.stop(.interrupted) }
            }
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }
    }

    private func tickMetering() {
        guard isRecording, let recorder else { return }
        recorder.updateMeters()
        let current = recorder.currentTime
        elapsed = current
        let rawPower = recorder.averagePower(forChannel: 0)
        audioLevel = AudioMeterNormalizer.normalize(power: rawPower, previous: audioLevel)

        if current >= 110.0 && !didWarnApproachingLimit {
            didWarnApproachingLimit = true
            Haptics.playApproachingLimitWarning()
            VoiceOverAnnouncement.approachingLimit()
        }
    }

    func stop(_ reason: RecordingEnd = .submitted) {
        guard isRecording else { return }
        // stop() closes the file; also finish explicitly for interruptions, which omit the delegate callback.
        recorder?.stop()
        finish(reason)
    }

    private func finish(_ reason: RecordingEnd) {
        guard isRecording else { return }
        isRecording = false
        timer?.invalidate()
        timer = nil
        audioLevel = 0.0
        recorder = nil
        didWarnApproachingLimit = false
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        interruptionObserver = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if reason.shouldSend {
            Haptics.playRecordStop()
        } else if reason == .cancelled {
            Haptics.playSelection()
        } else {
            Haptics.playWarning()
        }
        onFinish?(reason)
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.recorder === recorder else { return }
            finish(flag ? .durationLimit : .failed)
        }
    }
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.recorder === recorder else { return }
            finish(.failed)
        }
    }
}

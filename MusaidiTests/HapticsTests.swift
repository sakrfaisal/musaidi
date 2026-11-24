import Testing
import Foundation
import AVFoundation
@testable import Musaidi

// MARK: - Haptics, Audio Metering, and VoiceOver Test Suite

@Suite @MainActor struct HapticsTests {

    // MARK: - Audio Normalization Math & Boundary Tests

    @Test func testNormalizerSilenceAndNoiseFloorClamping() {
        // At or below -50 dBFS, normalized target is 0.0
        let levelAtFloor = AudioMeterNormalizer.normalize(power: -50.0, previous: 0.0)
        #expect(levelAtFloor == 0.0)

        let levelBelowFloor = AudioMeterNormalizer.normalize(power: -80.0, previous: 0.0)
        #expect(levelBelowFloor == 0.0)

        let levelDigitalSilence = AudioMeterNormalizer.normalize(power: -160.0, previous: 0.0)
        #expect(levelDigitalSilence == 0.0)
    }

    @Test func testNormalizerPeakAndUpperClamping() {
        // From 0.0, a 0 dBFS input with attack alpha 0.50 rises to 0.50
        let levelAtZero = AudioMeterNormalizer.normalize(power: 0.0, previous: 0.0)
        #expect(levelAtZero == 0.50)

        // Steady-state 0 dBFS converges towards 1.0 and does not exceed 1.0
        var level: Float = 0.0
        for _ in 0..<20 {
            level = AudioMeterNormalizer.normalize(power: 0.0, previous: level)
        }
        #expect(level > 0.99 && level <= 1.0)

        // Values exceeding 0 dBFS clamp to 1.0 ceiling
        let levelAboveMax = AudioMeterNormalizer.normalize(power: +5.0, previous: 1.0)
        #expect(levelAboveMax == 1.0)
    }

    @Test func testNormalizerLinearDecibelMapping() {
        // Target calculation: (dB + 50.0) / 50.0
        // -25 dBFS -> target is 25.0 / 50.0 = 0.50
        // With attack alpha 0.50 from 0.0: 0.50 * 0.50 = 0.25
        let levelMid = AudioMeterNormalizer.normalize(power: -25.0, previous: 0.0)
        #expect(abs(levelMid - 0.25) < 0.001)

        // With steady state from 0.50:
        let levelMidSteady = AudioMeterNormalizer.normalize(power: -25.0, previous: 0.50)
        #expect(abs(levelMidSteady - 0.50) < 0.001)

        // -10 dBFS -> target is 40.0 / 50.0 = 0.80
        let levelEighty = AudioMeterNormalizer.normalize(power: -10.0, previous: 0.80)
        #expect(abs(levelEighty - 0.80) < 0.001)
    }

    @Test func testNormalizerAsymmetricAttackAndDecay() {
        // Attack alpha = 0.50 (fast rise)
        let attackStep = AudioMeterNormalizer.normalize(power: 0.0, previous: 0.0)
        #expect(abs(attackStep - 0.50) < 0.001)

        // Decay alpha = 0.15 (smooth decay)
        // From 1.0 to silence (-50 dBFS, target 0.0): (1.0 * 0.85) + (0.0 * 0.15) = 0.85
        let decayStep = AudioMeterNormalizer.normalize(power: -50.0, previous: 1.0)
        #expect(abs(decayStep - 0.85) < 0.001)
    }

    @Test func testNormalizerSilenceFloorSnap() {
        // When level drops below silenceFloor (0.005), it snaps to 0.0
        let nearSilence = AudioMeterNormalizer.normalize(power: -50.0, previous: 0.004)
        #expect(nearSilence == 0.0)
    }

    @Test func testNormalizerNonFiniteProtection() {
        #expect(AudioMeterNormalizer.normalize(power: .nan, previous: 0.5) == 0.0)
        #expect(AudioMeterNormalizer.normalize(power: .infinity, previous: 0.5) == 0.0)
        #expect(AudioMeterNormalizer.normalize(power: -.infinity, previous: 0.5) == 0.0)
    }

    // MARK: - Haptic Trigger & Feedback Tests

    @Test func testRecordStartTriggersMediumImpact() {
        Haptics.lastPlayedFeedback = nil
        Haptics.playRecordStart()
        #expect(Haptics.lastPlayedFeedback == .recordStart)
    }

    @Test func testRecordStopTriggersLightImpact() {
        Haptics.lastPlayedFeedback = nil
        Haptics.playRecordStop()
        #expect(Haptics.lastPlayedFeedback == .recordStop)
    }

    @Test func testApproachingLimitTriggersWarningPulse() {
        Haptics.lastPlayedFeedback = nil
        Haptics.playApproachingLimitWarning()
        #expect(Haptics.lastPlayedFeedback == .approachingLimitWarning)
    }

    @Test func testSaveSuccessTriggersSuccessFeedback() {
        Haptics.lastPlayedFeedback = nil
        Haptics.playSuccess()
        #expect(Haptics.lastPlayedFeedback == .success)
    }

    @Test func testWarningAndSelectionTriggers() {
        Haptics.lastPlayedFeedback = nil
        Haptics.playWarning()
        #expect(Haptics.lastPlayedFeedback == .warning)

        Haptics.lastPlayedFeedback = nil
        Haptics.playSelection()
        #expect(Haptics.lastPlayedFeedback == .selection)

        Haptics.lastPlayedFeedback = nil
        Haptics.playError()
        #expect(Haptics.lastPlayedFeedback == .error)
    }

    @Test func testPrewarmAndHardwareGuardsSafety() {
        // Pre-warming must be safe to call at any time
        Haptics.prepareRecordStart()

        #if targetEnvironment(simulator)
        #expect(Haptics.isSupported == false)
        #endif

        // Toggling isEnabled suppresses output safely without error
        Haptics.isEnabled = false
        Haptics.lastPlayedFeedback = nil
        Haptics.playRecordStart()
        // Under DEBUG, lastPlayedFeedback records call, but hardware execution is guarded
        Haptics.isEnabled = true
    }

    // MARK: - Acoustic Confirmation Earcons Tests (R-21)

    @Test func testEarconsTriggersAndSoundIDs() {
        Earcons.lastPlayedSound = nil
        Earcons.playRecordStart()
        #expect(Earcons.lastPlayedSound == .recordStart)
        #expect(Earcons.recordStartSoundID == 1113)

        Earcons.lastPlayedSound = nil
        Earcons.playRecordStop()
        #expect(Earcons.lastPlayedSound == .recordStop)
        #expect(Earcons.recordStopSoundID == 1114)

        Earcons.lastPlayedSound = nil
        Earcons.playSuccess()
        #expect(Earcons.lastPlayedSound == .success)
        #expect(Earcons.successSoundID != nil)

        Earcons.lastPlayedSound = nil
        Earcons.playWarning()
        #expect(Earcons.lastPlayedSound == .warning)
        #expect(Earcons.warningSoundID == 1053)
    }

    @Test func testBundledSuccessSoundIsBriefQuietAndDecodable() throws {
        let url = try #require(Earcons.successSoundURL)
        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.processingFormat.sampleRate
        #expect(duration >= 0.06 && duration <= 0.3)
        #expect(file.processingFormat.channelCount == 1)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channel = try #require(buffer.floatChannelData?[0])
        let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
        let peak = samples.reduce(Float.zero) { max($0, abs($1)) }
        #expect(peak > 0.01 && peak <= 0.15)
        #expect(abs(samples[0]) < 0.001)
        #expect(abs(samples[samples.count - 1]) < 0.001)
    }

    @Test func testHapticsDefaultsAndPersistence() {
        #expect(Haptics.defaultsKey == "hapticFeedbackEnabled")

        Haptics.resetOverride()
        UserDefaults.standard.removeObject(forKey: Haptics.defaultsKey)
        #expect(Haptics.isEnabled == true)

        Haptics.isEnabled = false
        #expect(Haptics.isEnabled == false)
        #expect(UserDefaults.standard.bool(forKey: Haptics.defaultsKey) == false)

        Haptics.resetOverride()
        #expect(Haptics.isEnabled == false)

        Haptics.isEnabled = true
        #expect(Haptics.isEnabled == true)
        #expect(UserDefaults.standard.bool(forKey: Haptics.defaultsKey) == true)

        Haptics.resetOverride()
        UserDefaults.standard.removeObject(forKey: Haptics.defaultsKey)
    }

    @Test func testEarconsDefaultsAndPersistence() {
        #expect(Earcons.defaultsKey == "acousticEarconsEnabled")

        Earcons.resetOverride()
        UserDefaults.standard.removeObject(forKey: Earcons.defaultsKey)
        #expect(Earcons.isEnabled == true)

        Earcons.isEnabled = false
        #expect(Earcons.isEnabled == false)
        #expect(UserDefaults.standard.bool(forKey: Earcons.defaultsKey) == false)

        Earcons.lastPlayedSound = nil
        Earcons.playRecordStart()
        #expect(Earcons.lastPlayedSound == nil)
        Earcons.playSuccess()
        #expect(Earcons.lastPlayedSound == nil)

        Earcons.resetOverride()
        #expect(Earcons.isEnabled == false)

        Earcons.isEnabled = true
        #expect(Earcons.isEnabled == true)
        #expect(UserDefaults.standard.bool(forKey: Earcons.defaultsKey) == true)

        Earcons.lastPlayedSound = nil
        Earcons.playRecordStart()
        #expect(Earcons.lastPlayedSound == .recordStart)

        Earcons.resetOverride()
        UserDefaults.standard.removeObject(forKey: Earcons.defaultsKey)
    }

    // MARK: - VoiceOver Accessibility Announcements

    @Test func testVoiceOverRecordStartAnnouncement() {
        VoiceOverAnnouncement.lastAnnouncedMessage = nil
        VoiceOverAnnouncement.recordStart()
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "بدأ تسجيل الصوت، تحدث الآن")
    }

    @Test func testVoiceOverSaveSuccessAnnouncement() {
        VoiceOverAnnouncement.lastAnnouncedMessage = nil
        VoiceOverAnnouncement.saveSuccess(isReminder: true)
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "تم حفظ التذكير")

        VoiceOverAnnouncement.lastAnnouncedMessage = nil
        VoiceOverAnnouncement.saveSuccess(isReminder: false)
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "تم الحفظ")
    }

    @Test func testVoiceOverApproachingLimitAndCompletionAnnouncements() {
        VoiceOverAnnouncement.lastAnnouncedMessage = nil
        VoiceOverAnnouncement.approachingLimit()
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "تبقت عشر ثوانٍ على انتهاء التسجيل")

        VoiceOverAnnouncement.lastAnnouncedMessage = nil
        VoiceOverAnnouncement.completion()
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "تم إكمال التذكير")
    }

    @Test func testVoiceOverBroadcastDirectCall() {
        VoiceOverAnnouncement.lastAnnouncedMessage = nil
        VoiceOverAnnouncement.broadcast("رسالة اختبارية")
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == "رسالة اختبارية")

        // Empty message is ignored
        VoiceOverAnnouncement.lastAnnouncedMessage = nil
        VoiceOverAnnouncement.broadcast("")
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == nil)

        // Disabled state suppresses announcements
        VoiceOverAnnouncement.isEnabled = false
        VoiceOverAnnouncement.broadcast("رسالة ملغاة")
        #expect(VoiceOverAnnouncement.lastAnnouncedMessage == nil)
        VoiceOverAnnouncement.isEnabled = true
    }
}

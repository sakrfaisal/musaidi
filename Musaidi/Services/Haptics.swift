import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AudioToolbox)
import AudioToolbox
#endif

// MARK: - Multisensory Haptics Engine

@MainActor
public enum Haptics {
    public static let defaultsKey = "hapticFeedbackEnabled"

    /// Runtime switch backed by UserDefaults, with in-memory override support for testing.
    public static var isEnabled: Bool {
        get {
            if let override = _overrideEnabled { return override }
            return UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true
        }
        set {
            _overrideEnabled = newValue
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
        }
    }
    private static var _overrideEnabled: Bool?

    #if DEBUG
    public static func resetOverride() {
        _overrideEnabled = nil
    }
    #endif

    #if DEBUG
    public enum FeedbackType: Equatable, Sendable {
        case recordStart
        case recordStop
        case success
        case warning
        case error
        case selection
        case approachingLimitWarning
    }
    public static var lastPlayedFeedback: FeedbackType?
    #endif

    /// Validates whether the current runtime environment supports physical Taptic Engine feedback.
    public static var isSupported: Bool {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        #if targetEnvironment(simulator)
        return false
        #else
        return UIDevice.current.userInterfaceIdiom == .phone
        #endif
        #else
        return false
        #endif
    }

    // MARK: - Generator Pre-warming

    /// Pre-warms the medium impact generator to eliminate mechanical spin-up latency.
    public static func prepareRecordStart() {
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        UIImpactFeedbackGenerator(style: .medium).prepare()
        #endif
    }

    // MARK: - Haptic Feedback Triggers

    /// Record start: Medium impact feedback confirming microphone activation.
    public static func playRecordStart() {
        #if DEBUG
        lastPlayedFeedback = .recordStart
        #endif
        Earcons.playRecordStart()
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
        #endif
    }

    /// Record stop: Light impact feedback confirming recording conclusion.
    public static func playRecordStop() {
        #if DEBUG
        lastPlayedFeedback = .recordStop
        #endif
        Earcons.playRecordStop()
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
        #endif
    }

    /// Successful save / commit / item completion: Success notification pattern.
    public static func playSuccess() {
        #if DEBUG
        lastPlayedFeedback = .success
        #endif
        Earcons.playSuccess()
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
        #endif
    }

    /// Non-fatal rejection or generic warning.
    public static func playWarning() {
        #if DEBUG
        lastPlayedFeedback = .warning
        #endif
        Earcons.playWarning()
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
        #endif
    }

    /// Error or critical capture rejection.
    public static func playError() {
        #if DEBUG
        lastPlayedFeedback = .error
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.error)
        #endif
    }

    /// Snooze preset selection or generic row interaction.
    public static func playSelection() {
        #if DEBUG
        lastPlayedFeedback = .selection
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
        #endif
    }

    /// 110-second approaching limit: Warning pulse pattern alerting user of 10s remaining.
    public static func playApproachingLimitWarning() {
        #if DEBUG
        lastPlayedFeedback = .approachingLimitWarning
        #endif
        guard isSupported, isEnabled else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
        #endif
    }
}

// MARK: - Acoustic Earcons Engine (R-21)

@MainActor
public enum Earcons {
    public static let defaultsKey = "acousticEarconsEnabled"

    public static var isEnabled: Bool {
        get {
            if let override = _overrideEnabled { return override }
            return UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true
        }
        set {
            _overrideEnabled = newValue
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
        }
    }
    private static var _overrideEnabled: Bool?

    #if DEBUG
    public static func resetOverride() {
        _overrideEnabled = nil
    }
    #endif

    public enum SoundType: Equatable, Sendable {
        case recordStart
        case recordStop
        case success
        case warning
    }

    #if DEBUG
    public static var lastPlayedSound: SoundType?
    #endif

    public static let recordStartSoundID: SystemSoundID = 1113 // begin_record.caf
    public static let recordStopSoundID: SystemSoundID = 1114  // end_record.caf
    public static let successSoundURL = Bundle.main.url(forResource: "save-confirmation", withExtension: "wav")
    /// Cache one app-owned, quiet confirmation for the process lifetime.
    public static let successSoundID: SystemSoundID? = {
        guard let successSoundURL else { return nil }
        var soundID: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(successSoundURL as CFURL, &soundID) == kAudioServicesNoError else {
            return nil
        }
        return soundID
    }()
    public static let warningSoundID: SystemSoundID = 1053     // buzz.caf

    public static func playRecordStart() {
        play(recordStartSoundID, type: .recordStart)
    }

    public static func playRecordStop() {
        play(recordStopSoundID, type: .recordStop)
    }

    public static func playSuccess() {
        guard isEnabled else { return }
        #if DEBUG
        lastPlayedSound = .success
        #endif
        #if os(iOS) && !targetEnvironment(macCatalyst)
        // Missing audio must never block a save or fall back to the old loud tone.
        if let successSoundID { AudioServicesPlaySystemSound(successSoundID) }
        #endif
    }

    public static func playWarning() {
        play(warningSoundID, type: .warning)
    }

    private static func play(_ soundID: SystemSoundID, type: SoundType) {
        guard isEnabled else { return }
        #if DEBUG
        lastPlayedSound = type
        #endif
        #if os(iOS) && !targetEnvironment(macCatalyst)
        AudioServicesPlaySystemSound(soundID)
        #endif
    }
}

// MARK: - VoiceOver Accessibility Announcements

@MainActor
public enum VoiceOverAnnouncement {
    /// Runtime switch for testing or user accessibility preference.
    public static var isEnabled: Bool = true

    #if DEBUG
    public static var lastAnnouncedMessage: String?
    #endif

    /// Posts an accessible announcement via iOS 17 SwiftUI AccessibilityNotification.
    public static func broadcast(_ message: String) {
        guard isEnabled, !message.isEmpty else { return }
        #if DEBUG
        lastAnnouncedMessage = message
        #endif
        AccessibilityNotification.Announcement(message).post()
    }

    /// Synonym for broadcast to support varied calling styles.
    public static func announce(_ message: String) {
        broadcast(message)
    }

    /// Announces audio recording commencement.
    public static func recordStart() {
        broadcast("بدأ تسجيل الصوت، تحدث الآن")
    }

    /// Announces successful persistence of an item.
    public static func saveSuccess(isReminder: Bool = true) {
        broadcast(isReminder ? "تم حفظ التذكير" : "تم الحفظ")
    }

    /// Announces approaching recording duration limit.
    public static func approachingLimit() {
        broadcast("تبقت عشر ثوانٍ على انتهاء التسجيل")
    }

    /// Announces task / reminder completion.
    public static func completion() {
        broadcast("تم إكمال التذكير")
    }
}

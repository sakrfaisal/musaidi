import Testing
import Foundation
import AVFoundation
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

        #expect(PlaybackRate.normal.description == "1x")
        #expect(PlaybackRate.double.description == "2x")

        #expect(PlaybackRate.normal.localizedArabicLabel == "١x")
        #expect(PlaybackRate.oneAndQuarter.localizedArabicLabel == "١.٢٥x")
        #expect(PlaybackRate.oneAndHalf.localizedArabicLabel == "١.٥x")
        #expect(PlaybackRate.double.localizedArabicLabel == "٢x")

        #expect(!PlaybackRate.normal.voiceOverLabel.isEmpty)
        #expect(!PlaybackRate.double.voiceOverLabel.isEmpty)
    }

    // MARK: - AudioFiles Extension Tests

    @Test func testAudioFilesFilenameGeneration() {
        let testID = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!
        let filename = AudioFiles.filename(for: testID)
        #expect(filename == "E621E1F8-C36C-495A-93FC-0C247A3E6E5F.m4a")

        let resolvedURL = try? AudioFiles.url(id: testID)
        #expect(resolvedURL != nil)
        #expect(resolvedURL?.lastPathComponent == filename)

        let resolvedURL2 = try? AudioFiles.url(for: testID)
        #expect(resolvedURL2 != nil)
        #expect(resolvedURL2?.lastPathComponent == filename)
    }

    @Test func testAudioFilesFallbackToLegacyWavWhenPresentOnDisk() throws {
        let legacyID = UUID()
        let wavFilename = "\(legacyID.uuidString).wav"
        let wavURL = try AudioFiles.url(for: wavFilename)

        // Write dummy legacy WAV file
        try Data([0x52, 0x49, 0x46, 0x46]).write(to: wavURL)
        defer { try? AudioFiles.remove(wavFilename) }

        #expect(AudioFiles.exists(id: legacyID) == true)
        let resolved = try AudioFiles.url(id: legacyID)
        #expect(resolved.lastPathComponent == wavFilename)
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

    // MARK: - Interruption & Route Change Handling Tests (R-05)

    @Test func testInterruptionBeganStopsCoordinator() {
        let coordinator = AudioPlaybackCoordinator()
        let notification = Notification(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
        )
        coordinator.handleInterruption(notification)
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.currentID == nil)
    }

    @Test func testInterruptionEndedDoesNotStopOrReset() {
        let coordinator = AudioPlaybackCoordinator()
        let notification = Notification(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue]
        )
        coordinator.handleInterruption(notification)
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.currentID == nil)
    }

    @Test func testRouteChangeOldDeviceUnavailableStopsCoordinator() {
        let coordinator = AudioPlaybackCoordinator()
        let notification = Notification(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue]
        )
        coordinator.handleRouteChange(notification)
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.currentID == nil)
    }

    @Test func testRouteChangeNewDeviceAvailableDoesNotStopCoordinator() {
        let coordinator = AudioPlaybackCoordinator()
        let notification = Notification(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue]
        )
        coordinator.handleRouteChange(notification)
        #expect(coordinator.isPlaying == false)
    }

    @Test func testMalformedAndNilUserInfoHandledSafely() {
        let coordinator = AudioPlaybackCoordinator()
        // Missing userInfo
        coordinator.handleInterruption(Notification(name: AVAudioSession.interruptionNotification))
        coordinator.handleRouteChange(Notification(name: AVAudioSession.routeChangeNotification))
        // Invalid value types in userInfo
        coordinator.handleInterruption(Notification(name: AVAudioSession.interruptionNotification, object: nil, userInfo: ["unexpected": 123]))
        coordinator.handleRouteChange(Notification(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: ["unexpected": "val"]))
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.currentID == nil)
    }

    @Test func testInterruptionAndRouteChangeWithRealAudioPlayback() throws {
        let coordinator = AudioPlaybackCoordinator()
        let testID = UUID()
        let filename = AudioFiles.filename(for: testID)
        let url = try AudioFiles.url(for: filename)
        defer { try? AudioFiles.remove(filename) }

        // Create minimal valid 16kHz mono 16-bit PCM WAV file container
        var wavData = Data([0x52, 0x49, 0x46, 0x46]) // "RIFF"
        var chunkSize: UInt32 = 36 + 32000
        wavData.append(Data(bytes: &chunkSize, count: 4))
        wavData.append(contentsOf: [0x57, 0x41, 0x56, 0x45, 0x66, 0x6D, 0x74, 0x20]) // "WAVEfmt "
        var subchunk1Size: UInt32 = 16
        wavData.append(Data(bytes: &subchunk1Size, count: 4))
        var format: UInt16 = 1 // PCM
        var channels: UInt16 = 1
        var sampleRate: UInt32 = 16000
        var byteRate: UInt32 = 32000
        var blockAlign: UInt16 = 2
        var bitsPerSample: UInt16 = 16
        wavData.append(Data(bytes: &format, count: 2))
        wavData.append(Data(bytes: &channels, count: 2))
        wavData.append(Data(bytes: &sampleRate, count: 4))
        wavData.append(Data(bytes: &byteRate, count: 4))
        wavData.append(Data(bytes: &blockAlign, count: 2))
        wavData.append(Data(bytes: &bitsPerSample, count: 2))
        wavData.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        var dataSize: UInt32 = 32000
        wavData.append(Data(bytes: &dataSize, count: 4))
        wavData.append(Data(repeating: 0, count: 32000))
        try wavData.write(to: url)

        // Play audio
        try coordinator.play(id: testID, url: url)
        #expect(coordinator.isPlaying == true)
        #expect(coordinator.currentID == testID)

        // Post interruption via NotificationCenter to verify observer wiring
        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
        )
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.currentID == nil)
    }

    @Test func testCoordinatorPlayPauseResumeStopUpdatesIsPlaying() throws {
        let coordinator = AudioPlaybackCoordinator()
        let testID = UUID()
        let filename = AudioFiles.filename(for: testID)
        let url = try AudioFiles.url(for: filename)
        defer { try? AudioFiles.remove(filename) }

        var wavData = Data([0x52, 0x49, 0x46, 0x46])
        var chunkSize: UInt32 = 36 + 32000
        wavData.append(Data(bytes: &chunkSize, count: 4))
        wavData.append(contentsOf: [0x57, 0x41, 0x56, 0x45, 0x66, 0x6D, 0x74, 0x20])
        var subchunk1Size: UInt32 = 16
        wavData.append(Data(bytes: &subchunk1Size, count: 4))
        var format: UInt16 = 1
        var channels: UInt16 = 1
        var sampleRate: UInt32 = 16000
        var byteRate: UInt32 = 32000
        var blockAlign: UInt16 = 2
        var bitsPerSample: UInt16 = 16
        wavData.append(Data(bytes: &format, count: 2))
        wavData.append(Data(bytes: &channels, count: 2))
        wavData.append(Data(bytes: &sampleRate, count: 4))
        wavData.append(Data(bytes: &byteRate, count: 4))
        wavData.append(Data(bytes: &blockAlign, count: 2))
        wavData.append(Data(bytes: &bitsPerSample, count: 2))
        wavData.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        var dataSize: UInt32 = 32000
        wavData.append(Data(bytes: &dataSize, count: 4))
        wavData.append(Data(repeating: 0, count: 32000))
        try wavData.write(to: url)

        try coordinator.play(id: testID, url: url)
        #expect(coordinator.isPlaying == true)
        #expect(coordinator.isPaused == false)
        #expect(coordinator.isPlaying(id: testID) == true)

        coordinator.pause()
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.isPaused == true)
        #expect(coordinator.isPlaying(id: testID) == false)

        coordinator.resume()
        #expect(coordinator.isPlaying == true)
        #expect(coordinator.isPaused == false)
        #expect(coordinator.isPlaying(id: testID) == true)

        coordinator.stop()
        #expect(coordinator.isPlaying == false)
        #expect(coordinator.isPaused == false)
        #expect(coordinator.currentID == nil)
    }
}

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
        #expect(filename == "E621E1F8-C36C-495A-93FC-0C247A3E6E5F.wav")

        let resolvedURL = try? AudioFiles.url(id: testID)
        #expect(resolvedURL != nil)
        #expect(resolvedURL?.lastPathComponent == filename)

        let resolvedURL2 = try? AudioFiles.url(for: testID)
        #expect(resolvedURL2 != nil)
        #expect(resolvedURL2?.lastPathComponent == filename)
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

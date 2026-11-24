import Foundation
import Testing
@testable import MusaidiCore

@MainActor @Suite(.serialized) struct AlarmProbeTests {
    @Test func schedulesOneAlarmWithFiveMinuteSnooze() async {
        let backend = FakeProbeBackend()
        let controller = AlarmProbeController(backend: backend)
        let due = Date().addingTimeInterval(120)
        await controller.schedule(due: due)
        #expect(backend.scheduledIDs == [AlarmProbeController.alarmID])
        #expect(backend.scheduledDue == due)
        #expect(backend.snoozeDuration == 300)
        #expect(controller.snapshot.state == .scheduled)
        #expect(controller.message != nil)
    }

    @Test func refusedPermissionNeverSchedulesOrReportsSuccess() async {
        let backend = FakeProbeBackend()
        backend.permission = .notDetermined; backend.requestResult = .denied
        let controller = AlarmProbeController(backend: backend)
        await controller.schedule(due: Date().addingTimeInterval(120))
        #expect(backend.permissionRequests == 1)
        #expect(backend.scheduledIDs.isEmpty)
        #expect(controller.permission == .denied)
        #expect(controller.error != nil)
        #expect(controller.message == nil)
    }

    @Test func firstUseRequestsPermissionBeforeReadingProtectedRegistry() async {
        let backend = FakeProbeBackend(); backend.permission = .notDetermined
        let controller = AlarmProbeController(backend: backend)
        controller.refresh()
        #expect(controller.snapshot.state == .unknown)
        #expect(backend.readIDs.isEmpty)
        await controller.schedule(due: Date().addingTimeInterval(120))
        #expect(backend.permissionRequests == 1)
        #expect(controller.snapshot.state == .scheduled)
        #expect(controller.error == nil)
    }

    @Test(arguments: [ProbeAlarmState.scheduled, .ringing, .snoozing, .paused])
    func refreshAndRetryNeverRestartAnActiveAlarm(state: ProbeAlarmState) async {
        let backend = FakeProbeBackend()
        backend.current = .init(state: state, due: Date().addingTimeInterval(-60))
        let controller = AlarmProbeController(backend: backend)
        controller.refresh(); controller.refresh()
        await controller.schedule(due: Date().addingTimeInterval(120))
        #expect(controller.snapshot.state == state)
        #expect(backend.scheduledIDs.isEmpty)
        #expect(backend.cancelledIDs.isEmpty)
    }

    @Test func newControllerRecoversSameProbeWithoutScheduling() {
        let backend = FakeProbeBackend()
        backend.current = .init(state: .snoozing)
        let first = AlarmProbeController(backend: backend)
        first.refresh()
        let reopened = AlarmProbeController(backend: backend)
        reopened.refresh()
        #expect(reopened.snapshot.state == .snoozing)
        #expect(backend.readIDs.allSatisfy { $0 == AlarmProbeController.alarmID })
        #expect(backend.scheduledIDs.isEmpty)
    }

    @Test func failedReadPreventsSchedulingAndKeepsStateUnknown() async {
        let backend = FakeProbeBackend(); backend.failRead = true
        let controller = AlarmProbeController(backend: backend)
        await controller.schedule(due: Date().addingTimeInterval(120))
        #expect(controller.snapshot.state == .unknown)
        #expect(controller.message == nil)
        #expect(backend.scheduledIDs.isEmpty)
    }

    @Test func schedulingErrorNeverReportsSuccess() async {
        let backend = FakeProbeBackend(); backend.failSchedule = true
        let controller = AlarmProbeController(backend: backend)
        await controller.schedule(due: Date().addingTimeInterval(120))
        #expect(controller.error != nil)
        #expect(controller.message == nil)
    }

    @Test func acceptedButUnconfirmedScheduleNeverReportsSuccess() async {
        let backend = FakeProbeBackend(); backend.hideAfterSchedule = true
        let controller = AlarmProbeController(backend: backend)
        await controller.schedule(due: Date().addingTimeInterval(120))
        #expect(controller.error != nil)
        #expect(controller.message == nil)
    }

    @Test func cancelOnlyAddressesProbeAndConfirmsRemoval() {
        let backend = FakeProbeBackend(); backend.current = .init(state: .snoozing)
        let controller = AlarmProbeController(backend: backend)
        controller.cancel()
        #expect(backend.cancelledIDs == [AlarmProbeController.alarmID])
        #expect(controller.snapshot.state == .absent)
        #expect(controller.error == nil)
    }

    @Test func cancellationFailureDoesNotClaimRemoval() {
        let backend = FakeProbeBackend(); backend.failCancel = true
        let controller = AlarmProbeController(backend: backend)
        controller.cancel()
        #expect(controller.snapshot.state == .unknown)
        #expect(controller.message == nil)
        #expect(controller.error != nil)
    }

    @Test func missingAlarmIsNotAutomaticallyRearmed() {
        let backend = FakeProbeBackend()
        let controller = AlarmProbeController(backend: backend)
        controller.refresh()
        #expect(controller.snapshot.state == .absent)
        #expect(backend.scheduledIDs.isEmpty)
        #expect(backend.cancelledIDs.isEmpty)
    }

    @Test func pastDueIsRejectedBeforePermissionOrScheduling() async {
        let backend = FakeProbeBackend(); backend.permission = .notDetermined
        let controller = AlarmProbeController(backend: backend)
        let now = Date()
        await controller.schedule(due: now.addingTimeInterval(-1), now: now)
        #expect(backend.permissionRequests == 0)
        #expect(backend.scheduledIDs.isEmpty)
        #expect(controller.error != nil)
    }
}

@MainActor private final class FakeProbeBackend: AlarmProbeScheduling {
    var permission: ProbeAlarmPermission = .authorized
    var requestResult: ProbeAlarmPermission = .authorized
    var current = ProbeAlarmSnapshot(state: .absent)
    var scheduledIDs: [UUID] = []
    var cancelledIDs: [UUID] = []
    var readIDs: [UUID] = []
    var scheduledDue: Date?
    var snoozeDuration: TimeInterval?
    var permissionRequests = 0
    var failRead = false
    var failSchedule = false
    var failCancel = false
    var hideAfterSchedule = false
    func requestPermission() async throws -> ProbeAlarmPermission {
        permissionRequests += 1; permission = requestResult; return permission
    }
    func snapshot(id: UUID) throws -> ProbeAlarmSnapshot {
        readIDs.append(id)
        if failRead || permission != .authorized { throw ProbeFailure() }
        return current
    }
    func schedule(id: UUID, due: Date, snoozeDuration: TimeInterval) async throws {
        if failSchedule { throw ProbeFailure() }
        scheduledIDs.append(id); scheduledDue = due; self.snoozeDuration = snoozeDuration
        if !hideAfterSchedule { current = .init(state: .scheduled, due: due) }
    }
    func cancel(id: UUID) throws {
        if failCancel { throw ProbeFailure() }
        cancelledIDs.append(id); current = .init(state: .absent)
    }
    private struct ProbeFailure: Error {}
}

import AlarmKit
import Foundation
import MusaidiCore
import SwiftUI

@available(iOS 26.0, *)
@MainActor final class AlarmKitProbeBackend: AlarmProbeScheduling {
    private let manager = AlarmManager.shared

    var permission: ProbeAlarmPermission {
        switch manager.authorizationState {
        case .authorized: return .authorized
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    func requestPermission() async throws -> ProbeAlarmPermission {
        _ = try await manager.requestAuthorization()
        return permission
    }

    func snapshot(id: UUID) throws -> ProbeAlarmSnapshot {
        guard let alarm = try manager.alarms.first(where: { $0.id == id }) else { return .init(state: .absent) }
        let due: Date?
        if case .fixed(let date) = alarm.schedule { due = date } else { due = nil }
        let state: ProbeAlarmState
        switch alarm.state {
        case .scheduled: state = .scheduled
        case .alerting: state = .ringing
        case .countdown: state = .snoozing
        case .paused: state = .paused
        @unknown default: state = .unknown
        }
        return .init(state: state, due: due)
    }

    func schedule(id: UUID, due: Date, snoozeDuration: TimeInterval) async throws {
        guard due > Date() else { throw InputError.invalidDate }
        let snooze = AlarmButton(text: "غفوة 5 دقائق", textColor: .white, systemImageName: "zzz")
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = .init(title: "اختبار منبّه مساعدي", secondaryButton: snooze, secondaryButtonBehavior: .countdown)
        } else {
            alert = .init(title: "اختبار منبّه مساعدي",
                          stopButton: .init(text: "إيقاف", textColor: .white, systemImageName: "stop.circle"),
                          secondaryButton: snooze, secondaryButtonBehavior: .countdown)
        }
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert, countdown: .init(title: "غفوة · مساعدي")),
            metadata: MusaidiAlarmMetadata(title: "اختبار منبّه مساعدي"), tintColor: Theme.action)
        let configuration = AlarmManager.AlarmConfiguration(
            countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: snoozeDuration),
            schedule: .fixed(due), attributes: attributes, sound: .default)
        do { _ = try await manager.schedule(id: id, configuration: configuration) }
        catch AlarmManager.AlarmError.maximumLimitReached { throw CapacityError() }
    }

    func cancel(id: UUID) throws {
        // Only the fixed probe ID is managed by this backend's caller.
        if try manager.alarms.contains(where: { $0.id == id }) { try manager.cancel(id: id) }
    }

    private struct CapacityError: LocalizedError {
        var errorDescription: String? { "وصل النظام إلى حد المنبّهات المسموح. ألغِ منبّهًا ثم أعد المحاولة." }
    }
}

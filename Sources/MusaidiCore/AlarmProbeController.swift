import Foundation
import Observation

public enum ProbeAlarmPermission: Sendable { case notDetermined, denied, authorized }
public enum ProbeAlarmState: Sendable { case unknown, absent, scheduled, ringing, snoozing, paused }

public struct ProbeAlarmSnapshot: Sendable {
    public let state: ProbeAlarmState
    public let due: Date?
    public init(state: ProbeAlarmState, due: Date? = nil) { self.state = state; self.due = due }
}

/// A deliberately separate, single-alarm compatibility probe. It never touches saved tasks.
@MainActor public protocol AlarmProbeScheduling: AnyObject {
    var permission: ProbeAlarmPermission { get }
    func requestPermission() async throws -> ProbeAlarmPermission
    func snapshot(id: UUID) throws -> ProbeAlarmSnapshot
    func schedule(id: UUID, due: Date, snoozeDuration: TimeInterval) async throws
    func cancel(id: UUID) throws
}

@MainActor @Observable public final class AlarmProbeController {
    // Stable across launches, so a crash or reopening the screen cannot orphan a probe.
    public static let alarmID = UUID(uuidString: "C69E930A-7B60-4CFB-94D2-51D76468E6AA")!
    public static let snoozeDuration: TimeInterval = 300
    public private(set) var snapshot = ProbeAlarmSnapshot(state: .unknown)
    public private(set) var permission: ProbeAlarmPermission = .notDetermined
    public private(set) var isBusy = false
    public private(set) var error: String?
    public private(set) var message: String?
    @ObservationIgnored private let backend: any AlarmProbeScheduling

    public init(backend: any AlarmProbeScheduling) { self.backend = backend }

    public func refresh() {
        permission = backend.permission
        // Reading the registry may itself require authorization. Keep "unknown"
        // rather than treating an unreadable registry as an empty one.
        guard permission == .authorized else {
            snapshot = .init(state: .unknown); error = nil
            return
        }
        do { snapshot = try backend.snapshot(id: Self.alarmID); error = nil }
        catch { snapshot = .init(state: .unknown); self.error = error.localizedDescription }
    }

    public func schedule(due: Date, now: Date = Date()) async {
        guard !isBusy else { return }
        isBusy = true; error = nil; message = nil
        defer { isBusy = false; permission = backend.permission }
        do {
            guard due > now else { throw ProbeError.past }
            permission = backend.permission
            if permission == .notDetermined { permission = try await backend.requestPermission() }
            guard permission == .authorized else { throw ProbeError.denied }
            // Authorize before reading, then read before writing: never restart
            // an existing ring or snooze, and allow first-time authorization.
            snapshot = try backend.snapshot(id: Self.alarmID)
            guard snapshot.state == .absent else { throw ProbeError.active }
            try await backend.schedule(id: Self.alarmID, due: due, snoozeDuration: Self.snoozeDuration)
            snapshot = try backend.snapshot(id: Self.alarmID)
            guard snapshot.state != .absent && snapshot.state != .unknown else { throw ProbeError.unconfirmed }
            message = "تمت جدولة منبّه الاختبار. اقفل الشاشة وانتظر الرنين."
        } catch {
            self.error = error.localizedDescription
            // Reading is safe even if scheduling succeeded but confirmation failed.
            snapshot = (try? backend.snapshot(id: Self.alarmID)) ?? .init(state: .unknown)
        }
    }

    public func cancel() {
        guard !isBusy else { return }
        isBusy = true; error = nil; message = nil
        defer { isBusy = false; permission = backend.permission }
        do {
            try backend.cancel(id: Self.alarmID)
            snapshot = try backend.snapshot(id: Self.alarmID)
            guard snapshot.state == .absent else { throw ProbeError.unconfirmed }
            message = "لا يوجد منبّه اختبار نشط الآن."
        } catch {
            snapshot = .init(state: .unknown)
            self.error = error.localizedDescription
        }
    }
}

private enum ProbeError: LocalizedError {
    case past, active, denied, unconfirmed
    var errorDescription: String? {
        switch self {
        case .past: return "اختر موعدًا في المستقبل."
        case .active: return "يوجد منبّه اختبار نشط. ألغِه قبل جدولة اختبار جديد."
        case .denied: return "لم يُمنح إذن المنبّهات. فعّله من إعدادات مساعدي ثم أعد المحاولة."
        case .unconfirmed: return "تعذّر تأكيد حالة المنبّه من النظام. حدّث الحالة قبل إعادة المحاولة."
        }
    }
}

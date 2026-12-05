import Foundation
import MusaidiCore

// MARK: - Alerts

extension AppStore {
    func handleAlertAction(_ action: NotificationResponseAction) async {
        switch action {
        case .open(let id):
            selectedReminderID = id
        case .complete(let id):
            alertActions.enqueue(.complete(id))
            await drainAlertActions()
        case .snooze(let id):
            // The target is fixed now so a retry cannot push the reminder twice.
            alertActions.enqueue(.snooze(id, due: QuickSnooze.plusOneHour()))
            await drainAlertActions()
        }
    }

    func drainAlertActions() async {
        guard !isDrainingAlertActions, !isSaving, !isRestoring else { return }
        isDrainingAlertActions = true
        defer { isDrainingAlertActions = false }

        for queued in alertActions.actions {
            switch queued.action {
            case .complete(let id):
                guard let item = try? item(id) else {
                    alertActions.remove(queued.id)
                    continue
                }
                if item.completedAt != nil || item.kind != .reminder {
                    alertActions.remove(queued.id)
                } else if applyCompletion(item) {
                    alertActions.remove(queued.id)
                } else {
                    alertActions.markAttempt(queued.id)
                    reportActionIssue("تعذّر إتمام التذكير من الإشعار. افتح التطبيق وأعد المحاولة.")
                    return
                }
            case .snooze(let id, let due):
                guard let item = try? item(id), item.kind == .reminder, item.completedAt == nil else {
                    alertActions.remove(queued.id)
                    continue
                }
                guard due > Date() else {
                    alertActions.remove(queued.id)
                    reportActionIssue("تعذّر تنفيذ التأجيل لأن موعده مضى. افتح التذكير وحدّد موعدًا جديدًا.")
                    continue
                }
                var draft = item.draft
                draft.due = due
                if await save(id: id, draft: draft, showSuccess: false, drainsQueue: false) {
                    alertActions.remove(queued.id)
                } else {
                    alertActions.markAttempt(queued.id)
                    reportActionIssue("تعذّر تنفيذ التأجيل من الإشعار. سيبقى محفوظًا للمحاولة عند الفتح التالي.")
                    return
                }
            }
        }
    }

    func reportActionIssue(_ text: String) {
        alertIssueMessage = text
        alertIssueOffersSettings = false
    }

    func dismissAlertIssue() {
        alertIssueMessage = nil
        alertIssueOffersSettings = false
    }

    func alertState(for item: SavedItem) -> ReminderAlertState? {
        if item.kind != .reminder { return .notApplicable }
        if item.completedAt != nil { return .completed }
        return alertStates[item.id]
    }

    func alertState(for error: Error) -> ReminderAlertState {
        guard let error = error as? NotificationError else { return .needsRepair(.system) }
        switch error {
        case .denied: return .blocked(.permissionDenied)
        case .capacity: return .blocked(.capacity)
        case .alarmDenied: return .blocked(.alarmPermissionDenied)
        case .alarmCapacity: return .blocked(.capacity)
        case .alarmUnavailable: return .blocked(.unsupported)
        }
    }

    func updateAlertIssue(states: [UUID: ReminderAlertState]) {
        let issues = states.filter {
            switch $0.value {
            case .blocked, .needsRepair: return true
            default: return false
            }
        }
        guard !issues.isEmpty else {
            lastAlertIssueSignature = nil
            dismissAlertIssue()
            return
        }
        let signature = issues
            .map { "\($0.key.uuidString):\(String(describing: $0.value))" }
            .sorted()
            .joined(separator: "|")
        guard signature != lastAlertIssueSignature else { return }
        lastAlertIssueSignature = signature

        let blocks = issues.values.compactMap { state -> ReminderAlertBlock? in
            if case .blocked(let block) = state { return block }
            return nil
        }
        if blocks.contains(.permissionDenied) {
            alertIssueMessage = "الإشعارات غير مفعّلة لبعض المواعيد. المواعيد محفوظة وتظهر في القوائم."
            alertIssueOffersSettings = true
        } else if blocks.contains(.alarmPermissionDenied) || blocks.contains(.alarmPermissionNotDetermined) {
            alertIssueMessage = "إذن المنبّه غير ممنوح لبعض المواعيد. المواعيد محفوظة وتظهر في القوائم."
            alertIssueOffersSettings = true
        } else if blocks.contains(.capacity) {
            alertIssueMessage = "حد التنبيهات ممتلئ لبعض المواعيد. أكمل تذكيرًا أو احذفه ثم أعد المحاولة."
            alertIssueOffersSettings = false
        } else if blocks.contains(.unsupported) {
            alertIssueMessage = "بعض المواعيد مضبوطة على منبّه لا يدعمه هذا النظام. يمكنك تحويلها إلى إشعار."
            alertIssueOffersSettings = false
        } else {
            alertIssueMessage = "تعذّر تحديث بعض التنبيهات. المواعيد محفوظة وتظهر في القوائم."
            alertIssueOffersSettings = false
        }
    }
}

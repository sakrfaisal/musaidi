import Foundation
import MusaidiCore

// MARK: - Content Editing

extension AppStore {
    func contentSession(_ item: SavedItem) -> ContentSession? {
        item.editData.flatMap { try? JSONDecoder().decode(ContentSession.self, from: $0) }
    }

    func startContentEdit(_ item: SavedItem, voice: Bool) async {
        guard !isBusy, !recorder.isRecording else { return }
        if item.editData != nil && contentSession(item) == nil {
            errorMessage = "تعذّرت قراءة مسودة التعديل. ما زالت محفوظة."
            return
        }
        if !voice && contentSession(item) != nil { return }
        do {
            var session = contentSession(item) ?? ContentSession(baseline: item.draft, command: "حسّن الصياغة ورتّب المحتوى مع الحفاظ على العنوان وكل التفاصيل وحالات الإنجاز.")
            if voice {
                isStartingRecording = true
                defer { isStartingRecording = false }
                guard await recorder.permission() else { throw CocoaError(.userCancelled) }
                let priorEditData = item.editData
                let filename = AudioFiles.filename(for: UUID())
                let url = try AudioFiles.url(for: filename)
                playback.stop()
                editRecordingID = item.id
                editAudioFilename = filename
                editPreRecordingSessionData = priorEditData
                do { try recorder.start(url: url) }
                catch {
                    editRecordingID = nil
                    editAudioFilename = nil
                    editPreRecordingSessionData = nil
                    throw error
                }
            } else {
                item.editData = try JSONEncoder().encode(session); try persist()
                await processContentEdit(item)
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func processContentEdit(_ item: SavedItem) async {
        guard isForeground, !isBusy, !recorder.isRecording, var session = contentSession(item) else { return }
        isAssisting = true
        defer { isAssisting = false; Task { await processQueue() } }
        do {
            let audioURL = try session.audioFilename.map { try AudioFiles.url(for: $0) }
            let audio: Data? = try await {
                guard let audioURL else { return nil }
                return try await Task.detached(priority: .userInitiated) {
                    try AudioFiles.validateRecording(at: audioURL)
                    return try Data(contentsOf: audioURL)
                }.value
            }()
            var snapshot = session.baseline
            if let previous = session.history.last,
               let edit = try? JSONDecoder().decode(ContentEdit.self, from: Data(previous.utf8)) {
                snapshot.title = edit.title; snapshot.notes = edit.notes
            }
            let mimeType = session.audioFilename?.hasSuffix(".m4a") == true ? "audio/m4a" : "audio/wav"
            let input = CaptureInput(text: session.command, audio: audio, audioMimeType: mimeType, capturedAt: session.requestedAt, timeZoneID: TimeZone.current.identifier)
            if let contentEditProvider { session.candidate = try await contentEditProvider(input, snapshot) }
            else { session.candidate = try await assistantClient().edit(input: input, snapshot: snapshot) }
            if let candidate = session.candidate {
                session.candidate = try candidate.preservingChecks(from: snapshot.notes ?? snapshot.transcript,
                    cleanup: session.audioFilename == nil && session.history.isEmpty)
            }
            session.error = nil
        } catch { session.candidate = nil; session.error = error.localizedDescription; errorMessage = error.localizedDescription }
        item.editData = try? JSONEncoder().encode(session)
        do { try persist() } catch { errorMessage = error.localizedDescription }
    }

    func rejectContentEdit(_ item: SavedItem) {
        guard !isBusy, !recorder.isRecording else { return }
        let filename = contentSession(item)?.audioFilename
        item.editData = nil
        do { try persist(); try AudioFiles.remove(filename) } catch { errorMessage = error.localizedDescription }
    }

    func acceptContentEdit(_ item: SavedItem) async -> Bool {
        guard !isBusy, !recorder.isRecording, let session = contentSession(item), var edit = session.candidate else { return false }
        if item.draft != session.baseline {
            guard item.draft.hasOnlyChecklistModifications(from: session.baseline) else {
                errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."
                return false
            }
            let sourceNotes = item.notes ?? item.displayNotes ?? item.transcript
            do {
                edit = try edit.preservingChecks(from: sourceNotes, cleanup: false)
            } catch {
                errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."
                return false
            }
        }
        isAssisting = true
        defer { isAssisting = false }
        let previousTitle = item.title
        let previousNotes = item.notes
        let titleChanged = edit.title != previousTitle
        do {
            if titleChanged, item.kind == .reminder, item.completedAt == nil, let due = item.due, due > Date() {
                try await notifications.schedule(id: item.id, title: edit.title, due: due, alertType: item.alertType)
            }
            item.title = edit.title; item.notes = edit.notes; item.editData = nil
            do { try persist() }
            catch {
                item.title = previousTitle; item.notes = previousNotes
                if item.kind == .reminder, item.completedAt == nil, let due = item.due, due > Date() {
                    do {
                        try await notifications.schedule(id: item.id, title: previousTitle,
                                                         due: due, alertType: item.alertType)
                        alertStates[item.id] = .scheduled
                    } catch {
                        alertStates[item.id] = .needsRepair(.system)
                        reportActionIssue("تعذّر تحديث تنبيه التعديل. الموعد محفوظ ويحتاج إصلاحًا.")
                    }
                    updateAlertIssue(states: alertStates)
                }
                _ = try? persist()
                throw error
            }
            if titleChanged, item.kind == .reminder, item.completedAt == nil {
                alertStates[item.id] = .scheduled
                updateAlertIssue(states: alertStates)
            }
            try AudioFiles.remove(session.audioFilename)
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
}

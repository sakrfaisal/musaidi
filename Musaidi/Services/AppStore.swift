import Foundation
import SwiftData
import Observation
import MusaidiCore
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Background Task Management (R-07)

public protocol BackgroundTaskManaging: Sendable {
    func beginBackgroundTask(name: String?, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier
    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier)
}

#if canImport(UIKit)
public final class ApplicationBackgroundTaskManager: BackgroundTaskManaging, @unchecked Sendable {
    public init() {}
    public func beginBackgroundTask(name: String?, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: expirationHandler)
            }
        } else {
            return DispatchQueue.main.sync {
                UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: expirationHandler)
            }
        }
    }
    public func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                UIApplication.shared.endBackgroundTask(identifier)
            }
        } else {
            DispatchQueue.main.sync {
                UIApplication.shared.endBackgroundTask(identifier)
            }
        }
    }
}
#endif

public final class NoopBackgroundTaskManager: BackgroundTaskManaging, @unchecked Sendable {
    public init() {}
    public func beginBackgroundTask(name: String?, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
        .invalid
    }
    public func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {}
}

/// Whether a grouped review item can be saved in one batch, computed from the
/// draft the person is looking at rather than from the original proposal.
struct ReviewReadiness: Equatable {
    enum Status: Equatable { case ready, saved, blocked }
    let status: Status
    let reason: String?
    var isReady: Bool { status == .ready }
    static let ready = ReviewReadiness(status: .ready, reason: nil)
    static let saved = ReviewReadiness(status: .saved, reason: nil)
    static func blocked(_ reason: String) -> ReviewReadiness {
        ReviewReadiness(status: .blocked, reason: reason)
    }
}

struct GroupSaveResult: Equatable {
    let savedCount: Int
    /// Unsaved members keyed by id, each with a reason the person can act on.
    let remaining: [UUID: String]
}

@MainActor @Observable final class AppStore: ItemRepository {
    typealias ProposalProvider = @MainActor (CaptureInput, [String], AssistantPersona, @escaping @MainActor @Sendable (Int, Int) -> Void) async throws -> Proposal
    typealias AnalysisProvider = @MainActor (CaptureInput, [String], AssistantPersona) async throws -> AnalysisResult
    typealias ContentEditProvider = @MainActor (CaptureInput, ItemDraft) async throws -> ContentEdit
    @ObservationIgnored let analysisProvider: AnalysisProvider?
    @ObservationIgnored let contentEditProvider: ContentEditProvider?
    typealias LegacyProposalProvider = @MainActor (CaptureInput, [String], @escaping @MainActor @Sendable (Int, Int) -> Void) async throws -> Proposal
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored let context: ModelContext
    let recorder = AudioRecorder()
    let playback = AudioPlaybackCoordinator()
    @ObservationIgnored var isForeground = true
    let connectivity: Connectivity
    @ObservationIgnored let notifications: any ReminderScheduling
    @ObservationIgnored let alertActions: AlertActionQueue
    @ObservationIgnored var isDrainingAlertActions = false
    @ObservationIgnored let backgroundTaskManager: any BackgroundTaskManaging
    @ObservationIgnored var backgroundTaskExpired = false
    @ObservationIgnored let proposalProvider: ProposalProvider
    @ObservationIgnored let usesLiveAnalysis: Bool
    @ObservationIgnored let hasAPIConfiguration: Bool
    @ObservationIgnored var recordingID: UUID?
    @ObservationIgnored var started = false
    @ObservationIgnored var retryTask: Task<Void, Never>?
    var isAssisting = false
    var editRecordingID: UUID?
    var editAudioFilename: String?
    @ObservationIgnored var editPreRecordingSessionData: Data?
    var isProcessing = false
    private(set) var isSaving = false
    var isStartingRecording = false
    var isFinishingRecording = false
    @ObservationIgnored var finishingValidationID: UUID?
    private(set) var isRestoring = false
    var errorMessage: String? { didSet { errorOffersSettings = false } }
    var errorOffersSettings = false
    /// A non-blocking issue affecting one or more already-saved reminders.
    /// Saved reminders stay visible; only their system alert needs attention.
    var alertIssueMessage: String?
    var alertIssueOffersSettings = false
    /// Last known system state for each reminder's alert. Display only; never hides the item.
    var alertStates: [UUID: ReminderAlertState] = [:]
    @ObservationIgnored var lastAlertIssueSignature: String?
    var successID: UUID?
    var selectedReminderID: UUID?
    var isBusy: Bool { isProcessing || isSaving || isStartingRecording || isRestoring || isAssisting || isFinishingRecording }
    // Capturing is independent of the network worker. Database mutations remain on MainActor.
    var canAcceptCapture: Bool { !isStartingRecording && !isRestoring && !isAssisting && !isFinishingRecording }
    /// User-facing thinking state: active analysis, local persistence, or recording finalization.
    var isThinking: Bool { isProcessing || isSaving || isFinishingRecording }

    var persona: AssistantPersona {
        get {
            access(keyPath: \.persona)
            guard let raw = UserDefaults.standard.string(forKey: AssistantPersona.storageKey),
                  let p = AssistantPersona(rawValue: raw) else {
                return .default
            }
            return p
        }
        set {
            withMutation(keyPath: \.persona) {
                UserDefaults.standard.set(newValue.rawValue, forKey: AssistantPersona.storageKey)
            }
        }
    }

    init(container: ModelContainer, notifications: (any ReminderScheduling)? = nil,
         connectivity: Connectivity? = nil, proposalProvider: ProposalProvider? = nil,
         analysisProvider: AnalysisProvider? = nil, contentEditProvider: ContentEditProvider? = nil,
         backgroundTaskManager: (any BackgroundTaskManaging)? = nil,
         alertActions: AlertActionQueue? = nil) {
        self.container = container
        context = container.mainContext
        self.notifications = notifications ?? NotificationService()
        self.alertActions = alertActions ?? AlertActionQueue()
        self.connectivity = connectivity ?? Connectivity()
        self.analysisProvider = analysisProvider
        self.contentEditProvider = contentEditProvider
        #if canImport(UIKit)
        self.backgroundTaskManager = backgroundTaskManager ?? ApplicationBackgroundTaskManager()
        #else
        self.backgroundTaskManager = backgroundTaskManager ?? NoopBackgroundTaskManager()
        #endif
        usesLiveAnalysis = proposalProvider == nil
        hasAPIConfiguration = proposalProvider != nil || analysisProvider != nil || Config.isConfigured
        self.proposalProvider = proposalProvider ?? { input, projects, persona, progress in
            try await GeminiClient(apiKeys: Config.geminiAPIKeys, model: Config.geminiModel,
                                   attemptTimeout: Config.geminiAttemptTimeout)
                .propose(input: input, projects: projects, persona: persona, onAttempt: progress)
        }
        context.autosaveEnabled = false
        recorder.onFinish = { [weak self] reason in self?.finishRecording(reason) }
        self.connectivity.onReconnect = { [weak self] in Task { await self?.processQueue() } }
        if let service = self.notifications as? NotificationService {
            service.onResponse = { [weak self] action in
                await self?.handleAlertAction(action)
            }
        }
    }

    convenience init(container: ModelContainer, notifications: (any ReminderScheduling)? = nil,
                     connectivity: Connectivity? = nil, proposalProvider: @escaping LegacyProposalProvider) {
        self.init(container: container, notifications: notifications, connectivity: connectivity,
                  proposalProvider: { input, projects, _, progress in
            try await proposalProvider(input, projects, progress)
        })
    }

    func captures() throws -> [Capture] {
        try context.fetch(FetchDescriptor<Capture>(sortBy: [SortDescriptor(\.createdAt)]))
    }
    func items() throws -> [SavedItem] { try context.fetch(FetchDescriptor<SavedItem>()) }
    func projectNames() throws -> [String] {
        try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.name)])).map(\.name)
    }
    func capture(_ id: UUID) throws -> Capture? {
        var query = FetchDescriptor<Capture>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        return try context.fetch(query).first
    }
    func item(_ id: UUID) throws -> SavedItem? {
        var query = FetchDescriptor<SavedItem>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        return try context.fetch(query).first
    }

    func persist() throws {
        do { try context.save() } catch { context.rollback(); throw error }
    }

    func suspend() {
        isForeground = false
        retryTask?.cancel(); retryTask = nil
        recorder.stop(.interrupted)
        playback.stop()
    }

    func activate() async {
        isForeground = true
        guard !isBusy, !recorder.isRecording else { return }
        isRestoring = true
        do {
            if !started {
                for capture in try captures() {
                    if capture.state == .processing { capture.state = .queued }
                    if capture.state == .recording {
                        capture.state = .review
                        capture.message = "توقف التسجيل قبل إرساله. استمع إليه ثم أعد المعالجة أو سجّل من جديد."
                    }
                }
                try persist(); started = true
            }
            for capture in try captures() where capture.state == .deleting {
                try finishDeletion(capture)
            }
            let allItems = try items()
            // Keep every active reminder, including overdue ones, so an alarm that is
            // about to ring is never treated as an orphan and canceled.
            let retained = allItems.filter { $0.kind == .reminder && $0.completedAt == nil }
            await notifications.reconcile(keeping: Set(retained.map(\.id)))
            // Recover interrupted commits, including a crash between saving and scheduling.
            // A completed reminder may legitimately keep or lack a past date, so it is
            // always safe to finish its commit; notes need no date at all.
            for capture in try captures() where capture.state == .committing {
                guard let item = try item(capture.id) else {
                    capture.state = .review
                    capture.message = "لم يكتمل الحفظ السابق. راجع العنصر ثم احفظه."
                    try persist()
                    continue
                }
                if item.completedAt != nil || item.kind != .reminder
                    || item.due.map({ $0 > Date() }) == true {
                    await save(id: item.id, draft: item.draft, showSuccess: false)
                } else {
                    capture.state = .review
                    capture.message = "انتهى الموعد قبل إتمام الحفظ. اختر موعدًا جديدًا ثم احفظ."
                    capture.reviewDraftData = try JSONEncoder().encode(item.draft)
                    try persist()
                }
            }

            let expectations = retained.filter(\.isReady).compactMap { item -> ReminderExpectation? in
                guard let due = item.due, due > Date() else { return nil }
                return ReminderExpectation(id: item.id, title: item.title, due: due, alertType: item.alertType)
            }
            var states: [UUID: ReminderAlertState] = [:]
            for item in allItems {
                if item.kind != .reminder { states[item.id] = .notApplicable }
                else if item.completedAt != nil { states[item.id] = .completed }
            }

            if let inspected = await notifications.inspect(expectations) {
                // Differential repair: only missing, outdated, or duplicate alerts are written.
                for expectation in expectations {
                    var state = inspected[expectation.id] ?? .unknown
                    if case .needsRepair = state {
                        do {
                            try await notifications.schedule(id: expectation.id, title: expectation.title,
                                                             due: expectation.due, alertType: expectation.alertType)
                            state = .scheduled
                        } catch {
                            state = alertState(for: error)
                        }
                    }
                    states[expectation.id] = state
                }
            } else {
                // A scheduler without inspection support keeps the previous behavior.
                for expectation in expectations {
                    do {
                        try await notifications.schedule(id: expectation.id, title: expectation.title,
                                                         due: expectation.due, alertType: expectation.alertType)
                        states[expectation.id] = .scheduled
                    } catch {
                        states[expectation.id] = alertState(for: error)
                    }
                }
            }
            alertStates = states
            updateAlertIssue(states: states)
        } catch { errorMessage = error.localizedDescription }
        isRestoring = false
        await processQueue()
        await drainAlertActions()
        armRetry()
    }

    @discardableResult func submit(text: String) -> Bool {
        guard !text.trimmed.isEmpty, canAcceptCapture, !recorder.isRecording else { return false }
        guard text.count <= 20_000 else { errorMessage = "اكتب عنصرًا أقصر من 20 ألف حرف."; return false }
        do {
            context.insert(Capture(text: text.trimmed)); try persist()
            successID = nil
            Task { await processQueue() }
            return true
        } catch { errorMessage = "تعذّر حفظ النص محليًا: \(error.localizedDescription)"; return false }
    }

    func prepare(id: UUID, draft: ItemDraft) throws {
        let capture = try capture(id)
        let existingItem = try item(id)
        guard capture != nil || existingItem != nil else { throw InputError.invalidFields }
        if let capture, ![.review, .committing, .saved].contains(capture.state) {
            throw InputError.invalidFields
        }
        if let item = existingItem {
            item.apply(draft)
            if item.audioFilename == nil { item.audioFilename = capture?.audioFilename }
            item.isReady = false
        } else if let capture {
            context.insert(SavedItem(id: id, draft: draft, createdAt: capture.createdAt, audioFilename: capture.audioFilename))
        }
        capture?.state = .committing
        capture?.message = nil
        try persist()
    }

    func finish(id: UUID) throws {
        guard let item = try item(id) else { throw InputError.invalidFields }
        if let capture = try capture(id) {
            if item.audioFilename == nil { item.audioFilename = capture.audioFilename }
            capture.state = .saved
            capture.message = nil
        }
        item.isReady = true
        try persist()
    }

    @discardableResult func save(id: UUID, draft: ItemDraft, showSuccess: Bool = true,
                                 drainsQueue: Bool = true) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        errorMessage = nil
        defer {
            isSaving = false
            Task {
                await processQueue()
                // A save issued by the queue must not schedule another drain, or a
                // failing action would retry itself in a loop.
                if drainsQueue { await drainAlertActions() }
            }
        }
        let existing = try? item(id)
        // Differential edits apply only to a committed row. A prepared row that never finished
        // its first save must be treated as new so the retry actually arms the alert.
        let previousDraft = existing?.isReady == true ? existing?.draft : nil
        let previousReady = existing?.isReady
        let previousAlertState = alertStates[id]
        let previousCapture = try? capture(id)
        let previousCaptureState = previousCapture?.state
        let previousCaptureMessage = previousCapture?.message
        let isCompleted = existing?.completedAt != nil
        do {
            try await SavePipeline.save(id: id, draft: draft, projects: projectNames(), now: Date(),
                repository: self, scheduler: notifications, previous: previousDraft, isCompleted: isCompleted)
            if draft.kind != .reminder { alertStates[id] = .notApplicable }
            else if isCompleted { alertStates[id] = .completed }
            else { alertStates[id] = .scheduled }
            updateAlertIssue(states: alertStates)
            if showSuccess {
                successID = id
                Haptics.playSuccess()
                let announcement = draft.kind == .reminder ? (draft.alertType == .alarm ? "تم ضبط المنبّه" : "تم حفظ التذكير") : "تم الحفظ"
                VoiceOverAnnouncement.broadcast(announcement)
            }
            return true
        } catch {
            // An existing item must never be left hidden or on the new draft after a failure.
            // New items keep their prepared row so the person can retry the first save.
            if let existing, let previousDraft {
                existing.apply(previousDraft)
                existing.isReady = previousReady ?? false
                if previousCapture != nil, let capture = try? capture(id) {
                    capture.state = previousCaptureState ?? .saved
                    capture.message = previousCaptureMessage
                }
                try? persist()
                if existing.kind != .reminder {
                    alertStates[id] = .notApplicable
                } else if existing.completedAt != nil {
                    alertStates[id] = .completed
                } else if let due = previousDraft.due, due > Date() {
                    if let inspected = await notifications.inspect([
                        ReminderExpectation(id: id, title: previousDraft.title, due: due, alertType: previousDraft.alertType)
                    ]), let state = inspected[id] {
                        alertStates[id] = state
                    } else if error is NotificationError || error is InputError {
                        // SavePipeline validates and schedules the replacement before touching the prior alert.
                        alertStates[id] = previousAlertState ?? .scheduled
                    } else {
                        alertStates[id] = .needsRepair(.system)
                    }
                } else {
                    alertStates[id] = alertState(for: error)
                }
            } else if draft.kind == .reminder {
                alertStates[id] = alertState(for: error)
            }
            updateAlertIssue(states: alertStates)
            do {
                if let capture = try capture(id) { capture.message = error.localizedDescription }
                try persist()
            } catch {
                errorMessage = error.localizedDescription
                Haptics.playWarning()
                return false
            }
            errorMessage = error.localizedDescription
            errorOffersSettings = (error as? NotificationError)?.offersSettings == true
            Haptics.playWarning()
            return false
        }
    }

    func complete(id: UUID) {
        guard let item = try? item(id) else { return }
        complete(item)
    }

    @discardableResult
    func snooze(id: UUID, to newDue: Date = QuickSnooze.plusOneHour()) async -> Bool {
        guard let item = try? item(id), item.kind == .reminder, item.isReady, item.completedAt == nil else {
            return false
        }
        if isSaving || isRestoring {
            // Never drop the request: keep the exact target and apply it when the app is free.
            alertActions.enqueue(.snooze(id, due: newDue))
            reportActionIssue("سيُنفّذ التأجيل بعد انتهاء العملية الحالية.")
            return true
        }
        var draft = item.draft
        draft.due = newDue
        return await save(id: id, draft: draft, showSuccess: false)
    }

    func complete(_ item: SavedItem) {
        guard item.kind == .reminder, item.isReady, item.completedAt == nil else { return }
        if isSaving || isRestoring {
            alertActions.enqueue(.complete(item.id))
            reportActionIssue("سيُنفّذ إتمام التذكير بعد انتهاء العملية الحالية.")
            return
        }
        _ = applyCompletion(item)
    }

    @discardableResult
    func applyCompletion(_ item: SavedItem) -> Bool {
        do {
            item.completedAt = Date(); try persist()
            notifications.cancel(id: item.id)
            alertStates[item.id] = .completed
            Haptics.playSuccess()
            VoiceOverAnnouncement.broadcast("تم إكمال التذكير")
            return true
        } catch {
            errorMessage = error.localizedDescription
            Haptics.playWarning()
            return false
        }
    }

    // Callers must present a confirmation dialog, including Undo.
    @discardableResult func deleteCapture(id: UUID) -> Bool {
        guard !isBusy else { return false }
        do {
            let capture = try capture(id)
            let item = try item(id)
            guard capture != nil || item != nil else { return false }

            capture?.state = .deleting
            item?.isReady = false
            try persist()

            try finishDeletion(id: id, capture: capture, item: item)
            if successID == id { successID = nil }
            VoiceOverAnnouncement.broadcast("تم الحذف")
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }

    private func finishDeletion(_ capture: Capture) throws {
        try finishDeletion(id: capture.id, capture: capture, item: try item(capture.id))
    }

    private func finishDeletion(id: UUID, capture: Capture?, item: SavedItem?) throws {
        // Persist the user's confirmed intent first, so a crash cannot resurrect a deleted reminder.
        notifications.cancel(id: id)
        alertStates[id] = nil
        if playback.isActive(id: id) {
            playback.stop()
        }

        let filenamesToClean = Set([capture?.audioFilename, item?.audioFilename].compactMap { $0 })
        let allCaptures = try captures()
        let allItems = try items()

        for filename in filenamesToClean {
            let hasOtherCapture = allCaptures.contains { $0.id != id && $0.audioFilename == filename }
            let hasOtherItem = allItems.contains { $0.id != id && $0.audioFilename == filename }

            if !hasOtherCapture && !hasOtherItem {
                try AudioFiles.remove(filename)
            }
        }

        if let item {
            try AudioFiles.remove(contentSession(item)?.audioFilename)
            context.delete(item)
        }
        if let capture {
            context.delete(capture)
        }
        try persist()
    }

    func addProject(_ rawName: String) throws {
        let name = rawName.trimmed
        guard !name.isEmpty, name.count <= 100 else { throw InputError.invalidFields }
        guard try !projectNames().contains(name) else { return }
        context.insert(Project(name: name)); try persist()
    }

    enum ProjectRenameError: LocalizedError, Equatable {
        case duplicate
        var errorDescription: String? { "يوجد مشروع آخر بهذا الاسم بالفعل." }
    }

    func renameProject(_ project: Project, to rawName: String) throws {
        guard !isBusy else { return }
        let newName = rawName.trimmed
        guard !newName.isEmpty, newName.count <= 100 else { throw InputError.invalidFields }
        let oldName = project.name
        guard newName != oldName else { return }
        guard try !projectNames().contains(newName) else { throw ProjectRenameError.duplicate }

        for item in try items() where item.project == oldName {
            item.project = newName
        }

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        for capture in try captures() where capture.state != .saved {
            guard let data = capture.reviewDraftData,
                  var draft = try? decoder.decode(ItemDraft.self, from: data),
                  draft.project == oldName else { continue }
            draft.project = newName
            capture.reviewDraftData = try encoder.encode(draft)
        }

        project.name = newName
        try persist()
    }

    func deleteProject(_ project: Project) {
        guard !isBusy else { return }
        do {
            let deletedName = project.name
            for item in try items() where item.project == deletedName { item.project = nil }
            let decoder = JSONDecoder()
            let encoder = JSONEncoder()
            for capture in try captures() where capture.state != .saved {
                guard let data = capture.reviewDraftData,
                      var draft = try? decoder.decode(ItemDraft.self, from: data),
                      draft.project == deletedName else { continue }
                draft.project = nil
                capture.reviewDraftData = try encoder.encode(draft)
            }
            context.delete(project); try persist()
        } catch { errorMessage = error.localizedDescription }
    }

    @discardableResult func deleteAllPendingCaptures() -> Int {
        guard !isBusy, !recorder.isRecording else { return 0 }
        let pending = (try? captures())?.filter { $0.state != .saved } ?? []
        var deleted = 0
        for capture in pending {
            if deleteCapture(id: capture.id) {
                deleted += 1
            }
        }
        return deleted
    }

    func exportBackup(format: BackupExporter.ExportFormat) throws -> URL {
        let readyItems = try items().filter(\.isReady)
        let projects = try projectNames()
        let exportItems = readyItems.map { item in
            ExportItem(
                id: item.id,
                createdAt: item.createdAt,
                kind: item.kind,
                title: item.title,
                transcript: item.transcript,
                notes: item.notes,
                project: item.project,
                due: item.due,
                completedAt: item.completedAt,
                alertType: item.alertType
            )
        }
        let snapshot = BackupSnapshot(exportedAt: Date(), projects: projects, items: exportItems)
        let data: Data
        switch format {
        case .json:
            data = try BackupExporter.encodeJSON(snapshot)
        case .markdown:
            data = Data(BackupExporter.renderMarkdown(snapshot).utf8)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(BackupExporter.suggestedFilename(for: format))
        try data.write(to: url, options: .atomic)
        return url
    }

    func importBackup(from url: URL) async throws -> BackupImportResult {
        guard !isBusy, !recorder.isRecording else { throw BackupImportError.busy }
        let data = try await Task.detached(priority: .userInitiated) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            return try Data(contentsOf: url)
        }.value
        return try await importBackup(data: data)
    }

    func importBackup(data: Data) async throws -> BackupImportResult {
        guard !isBusy, !recorder.isRecording else { throw BackupImportError.busy }
        isRestoring = true
        defer {
            isRestoring = false
            Task {
                await processQueue()
                await drainAlertActions()
            }
        }

        let snapshot = try BackupExporter.decodeAndValidate(data)
        var existingProjects = Set(try projectNames())
        var existingIDs = Set(try items().map(\.id))

        var addedProjects = 0
        for name in snapshot.projects where existingProjects.insert(name).inserted {
            context.insert(Project(name: name))
            addedProjects += 1
        }

        var addedItems = 0
        var skippedItems = 0
        var newlyAddedReminders: [SavedItem] = []

        for exportItem in snapshot.items {
            if existingIDs.contains(exportItem.id) {
                skippedItems += 1
                continue
            }
            let draft = ItemDraft(
                transcript: exportItem.transcript,
                kind: exportItem.kind,
                title: exportItem.title,
                project: exportItem.project,
                due: exportItem.due,
                notes: exportItem.notes,
                alertType: exportItem.kind == .reminder ? exportItem.alertType : .notification
            )
            let saved = SavedItem(
                id: exportItem.id,
                draft: draft,
                createdAt: exportItem.createdAt,
                audioFilename: nil
            )
            saved.completedAt = exportItem.completedAt
            saved.isReady = true
            context.insert(saved)
            existingIDs.insert(exportItem.id)
            addedItems += 1

            if saved.kind != .reminder {
                alertStates[saved.id] = .notApplicable
            } else if saved.completedAt != nil {
                alertStates[saved.id] = .completed
            } else {
                newlyAddedReminders.append(saved)
            }
        }

        try persist()

        var scheduledAlerts = 0
        var failedAlerts = 0
        let now = Date()
        for reminder in newlyAddedReminders {
            if let due = reminder.due, due > now {
                do {
                    try await notifications.schedule(
                        id: reminder.id,
                        title: reminder.title,
                        due: due,
                        alertType: reminder.alertType
                    )
                    alertStates[reminder.id] = .scheduled
                    scheduledAlerts += 1
                } catch {
                    alertStates[reminder.id] = alertState(for: error)
                    failedAlerts += 1
                }
            } else {
                alertStates[reminder.id] = .unknown
            }
        }

        updateAlertIssue(states: alertStates)
        return BackupImportResult(
            addedProjects: addedProjects,
            addedItems: addedItems,
            skippedItems: skippedItems,
            scheduledAlerts: scheduledAlerts,
            failedAlerts: failedAlerts
        )
    }

    func audioURL(id: UUID) throws -> URL {
        guard let filename = try item(id)?.audioFilename ?? capture(id)?.audioFilename else { throw CocoaError(.fileNoSuchFile) }
        return try AudioFiles.url(for: filename)
    }
    func hasAudio(id: UUID) -> Bool {
        guard let url = try? audioURL(id: id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func toggleChecklist(_ item: SavedItem, line: Int) {
        guard !isBusy else { return }
        var lines = (item.notes ?? item.displayNotes ?? "").components(separatedBy: .newlines)
        guard lines.indices.contains(line) else { return }
        let indentation = String(lines[line].prefix(while: { $0.isWhitespace }))
        let value = lines[line].trimmed
        switch MarkdownBlock.parse(value) {
        case .check(let text, let checked): lines[line] = indentation + (checked ? "- [ ] " : "- [x] ") + text
        default: return
        }
        item.notes = lines.joined(separator: "\n")
        do { try persist(); Haptics.playSelection() } catch { errorMessage = error.localizedDescription }
    }

}

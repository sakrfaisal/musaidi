import SwiftUI
import SwiftData
#if DEBUG
import MusaidiCore
#endif

@main @MainActor struct MusaidiApp: App {
    @AppStorage("appAppearance") private var appearance = AppAppearance.system.rawValue
    private let container: ModelContainer?
    private let store: AppStore?
    private let startupError: String?
    init() {
        do {
            let schema = Schema([Capture.self, SavedItem.self, Project.self])
            #if DEBUG
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: RedesignPreview.enabled, cloudKitDatabase: .none)
            #else
            let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            #endif
            let container = try ModelContainer(for: schema, configurations: [configuration])
            #if DEBUG
            let store = RedesignPreview.enabled ? try RedesignPreview.makeStore(container) : AppStore(container: container)
            #else
            let store = AppStore(container: container)
            #endif
            self.container = container
            self.store = store
            self.startupError = nil
        } catch {
            self.container = nil; self.store = nil; self.startupError = error.localizedDescription
        }
    }
    @ViewBuilder private func appRoot(_ store: AppStore) -> some View {
        #if DEBUG
        if RedesignPreview.enabled { RedesignPreviewRoot(store: store) }
        else { RootView() }
        #else
        RootView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            if let container, let store {
                appRoot(store).environment(store).modelContainer(container)
                    .preferredColorScheme((AppAppearance(rawValue: appearance) ?? .system).colorScheme)
                    .environment(\.layoutDirection, .rightToLeft)
                    .environment(\.locale, Theme.locale)
                    .environment(\.calendar, Calendar(identifier: .gregorian))
            } else {
                ContentUnavailableView("تعذّر فتح بيانات مساعدي", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("أغلق التطبيق وافتحه مجددًا. لم نحذف أي بيانات.\n\(startupError ?? "")"))
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
    }
}

#if DEBUG
/// Explicit review entry. Its in-memory data and local providers never enter Release.
@MainActor enum RedesignPreview {
    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("-redesign-preview") }
    static var screen: String {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-redesign-screen"), arguments.indices.contains(index + 1) else { return "home" }
        return arguments[index + 1]
    }
    static let groupID = UUID(uuidString: "AF0CF453-982F-4AF8-9331-38D211500001")!
    static let editorID = UUID(uuidString: "AF0CF453-982F-4AF8-9331-38D211500002")!

    final class Scheduler: ReminderScheduling {
        func schedule(id: UUID, title: String, due: Date) async throws {}
        func cancel(id: UUID) {}
    }

    private static func fixtureAudio() throws -> String {
        let filename = groupID.uuidString + ".wav"
        let url = try AudioFiles.url(for: filename)
        if !FileManager.default.fileExists(atPath: url.path) {
            let byteCount: UInt32 = 16_000 * 2 * 8
            var wav = Data("RIFF".utf8)
            func append<T: FixedWidthInteger>(_ number: T) {
                var value = number.littleEndian
                withUnsafeBytes(of: &value) { wav.append(contentsOf: $0) }
            }
            append(byteCount + 36)
            wav.append(Data("WAVEfmt ".utf8))
            append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
            append(UInt32(16_000)); append(UInt32(32_000)); append(UInt16(2)); append(UInt16(16))
            wav.append(Data("data".utf8)); append(byteCount)
            wav.append(Data(count: Int(byteCount)))
            try wav.write(to: url, options: .atomic)
        }
        return filename
    }

    static func makeStore(_ container: ModelContainer) throws -> AppStore {
        let offline = screen == "offline"
        let store = AppStore(container: container, notifications: Scheduler(),
            connectivity: Connectivity(monitoring: false, initiallyOnline: !offline),
            proposalProvider: { input, _, _, _ in
                if screen == "processing" { try await Task.sleep(for: .seconds(25)) }
                return Proposal(transcript: input.text ?? "تسجيل تجريبي", type: .note,
                                title: "فكرة محفوظة", notes: "- التقاط الفكرة\n- مراجعة التفاصيل", project: nil,
                                due: nil, confidence: 1, question: nil)
            },
            contentEditProvider: { _, draft in
                ContentEdit(title: draft.title, notes: draft.notes ?? draft.transcript)
            })
        let context = store.context
        ["مساعدي", "قراءات", "أفكار شخصية"].forEach { context.insert(Project(name: $0)) }
        let source = "ذكّرني بمراجعة التصميم، واكتب ملاحظة عن تجربة التسجيل."
        let audioFilename = try fixtureAudio()
        let drafts = [
            ItemDraft(transcript: source, kind: .reminder, title: "مراجعة تصميم مساعدي", project: "مساعدي", due: .now.addingTimeInterval(7200)),
            ItemDraft(transcript: source, kind: .note, title: "ملاحظات مراجعة التصميم", project: "مساعدي", due: nil,
                      notes: "### تجربة التسجيل\n- [ ] وضوح بدء التسجيل\n- [x] تبسيط التنقل\n- [ ] مراجعة الخط والمسافات"),
            ItemDraft(transcript: "فكرة عن القراءة اليومية", kind: .idea, title: "فكرة صغيرة بعد كل قراءة", project: "قراءات", due: nil,
                      notes: "تدوين فكرة واحدة بعد قراءة عشر صفحات."),
            ItemDraft(transcript: "وقت القراءة", kind: .reminder, title: "وقت القراءة", project: "قراءات", due: .now.addingTimeInterval(28800), alertType: .alarm),
            ItemDraft(transcript: "مراجعة الملخص", kind: .reminder, title: "إرسال ملخص المشروع", project: "مساعدي", due: .now.addingTimeInterval(-3600))
        ]
        for draft in drafts {
            let capture = Capture(text: draft.transcript, state: .saved)
            let item = SavedItem(id: capture.id, draft: draft)
            if draft.kind == .note { capture.audioFilename = audioFilename; item.audioFilename = audioFilename }
            item.isReady = true
            context.insert(capture)
            context.insert(item)
        }
        for draft in [drafts[0], drafts[1]] {
            let capture = Capture(text: source, state: .review)
            capture.groupID = groupID
            capture.audioFilename = audioFilename
            capture.reviewDraftData = try JSONEncoder().encode(draft)
            let proposal = Proposal(transcript: source, type: draft.kind, title: draft.title, notes: draft.notes,
                                    project: draft.project, due: draft.due.map { ISO8601DateFormatter().string(from: $0) },
                                    confidence: 1, question: nil)
            capture.proposalData = try JSONEncoder().encode(proposal)
            context.insert(capture)
        }
        if screen.hasPrefix("editor") {
            let missingDate = screen == "editor-missing-date"
            let isNote = screen == "editor-note" || screen == "editor"
            let draft = ItemDraft(
                transcript: "ذكّرني أجيب ماء وقصاص أظافر من البقالة",
                kind: isNote ? .note : .reminder,
                title: "شراء أغراض من البقالة",
                project: screen == "editor-project" ? "مستلزمات المنزل" : nil,
                due: isNote || missingDate ? nil : .now.addingTimeInterval(7200),
                notes: "- [ ] شراء ماء\n- [ ] شراء قصاص أظافر"
            )
            let capture = Capture(id: editorID, text: draft.transcript, state: .review)
            capture.audioFilename = audioFilename
            capture.message = missingDate ? "متى تود أن أذكّرك بذلك؟" : nil
            capture.reviewDraftData = try JSONEncoder().encode(draft)
            context.insert(capture)
        }
        let completed = SavedItem(id: UUID(), draft: ItemDraft(
            transcript: "إرسال الملاحظات", kind: .reminder, title: "إرسال الملاحظات", project: "مساعدي",
            due: .now.addingTimeInterval(-7200)))
        completed.isReady = true; completed.completedAt = .now.addingTimeInterval(-3600)
        context.insert(completed)
        if offline || screen == "processing" {
            context.insert(Capture(text: "ملاحظة محفوظة محلياً في انتظار ترتيبها", state: .queued))
        }
        try context.save()
        return store
    }
}

@MainActor private struct RedesignPreviewRoot: View {
    let store: AppStore
    var body: some View {
        Group {
            switch RedesignPreview.screen {
            case "compact":
                RootView().frame(width: 375, height: 667).clipped()
                    .background(Theme.background).frame(maxWidth: .infinity, maxHeight: .infinity)
            case "recording": FocusedRecordingView(preview: true)
            case "review": GroupReview(groupID: RedesignPreview.groupID)
            case "editor", "editor-note", "editor-missing-date", "editor-date", "editor-project":
                if let capture = try? store.capture(RedesignPreview.editorID),
                   let draft = store.reviewDraft(capture.id) {
                    ItemEditor(id: capture.id, draft: draft, questions: capture.message)
                }
            case "detail":
                if let item = try? store.items().first(where: { $0.kind == .note }) {
                    NavigationStack { ItemDetailView(item: item) }
                }
            case "projects": ProjectsView()
            case "settings": NavigationStack { SettingsView() }
            case "onboarding": OnboardingView()
            default: RootView()
            }
        }
    }
}
#endif

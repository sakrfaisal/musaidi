import SwiftUI
import SwiftData

@main @MainActor struct MusaidiApp: App {
    @AppStorage("appAppearance") private var appearance = AppAppearance.system.rawValue
    private let container: ModelContainer?
    private let store: AppStore?
    private let startupError: String?
    init() {
        do {
            let schema = Schema([Capture.self, SavedItem.self, Project.self])
            let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            self.container = container; self.store = AppStore(container: container); self.startupError = nil
        } catch {
            self.container = nil; self.store = nil; self.startupError = error.localizedDescription
        }
    }
    var body: some Scene {
        WindowGroup {
            if let container, let store {
                RootView().environment(store).modelContainer(container)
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

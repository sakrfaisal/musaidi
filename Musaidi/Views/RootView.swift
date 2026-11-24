import SwiftUI
import UIKit

struct RootView: View {
    private enum Destination: String, Identifiable {
        case projects, settings, onboarding
        var id: String { rawValue }
    }
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var tab = 0
    @State private var destination: Destination?

    init() {
        #if DEBUG
        if RedesignPreview.enabled {
            _tab = State(initialValue: RedesignPreview.screen == "reminders" ? 1 : (RedesignPreview.screen == "library" ? 2 : 0))
        }
        #endif
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                HomeView(onShowReminders: { tab = 1 }).toolbar { utilityButtons }
            }
            .tabItem { Label("الآن", systemImage: "waveform") }.tag(0)
            NavigationStack { RemindersView().toolbar { utilityButtons } }
                .tabItem { Label("المواعيد", systemImage: "calendar") }.tag(1)
            NavigationStack { LibraryView().toolbar { utilityButtons } }
                .tabItem { Label("المكتبة", systemImage: "books.vertical") }.tag(2)
        }
        .tint(Theme.action)
        .onChange(of: tab) { _, _ in store.recorder.stop(.interrupted) }
        .onChange(of: store.selectedReminderID) { _, id in if id != nil { tab = 1 } }
        .sheet(item: $destination) { target in
            switch target {
            case .projects: ProjectsView()
            case .settings:
                NavigationStack {
                    SettingsView().toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("تم") { destination = nil }
                        }
                    }
                }.tint(Theme.action)
            case .onboarding:
                OnboardingView(onComplete: {
                    hasCompletedOnboarding = true
                    destination = nil
                }).interactiveDismissDisabled(!hasCompletedOnboarding)
            }
        }
        .onAppear {
            #if DEBUG
            guard !RedesignPreview.enabled else { return }
            #endif
            if !hasCompletedOnboarding { destination = .onboarding }
        }
        .alert("تعذّر إتمام العملية", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("حسنًا") { store.errorMessage = nil }
            if store.errorOffersSettings {
                Button("فتح الإعدادات") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        } message: { Text(store.errorMessage ?? "") }
        .task { await store.activate() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.activate() } }
            else if phase == .inactive { store.recorder.stop(.interrupted) }
            else if phase == .background { store.suspend() }
        }
    }

    private var utilityButtons: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("المشاريع", systemImage: "folder") { destination = .projects }
                .disabled(store.isBusy || store.recorder.isRecording)
            Button("الإعدادات", systemImage: "gearshape") { destination = .settings }
                .disabled(store.recorder.isRecording)
        }
    }
}

import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    @State private var showingOnboarding = false
    @State private var tab = 0
    @State private var showingProjects = false
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView().toolbar { projectsButton } }
                .tabItem { Label("الرئيسية", systemImage: "waveform.circle") }.tag(0)
            NavigationStack { RemindersView().toolbar { projectsButton } }
                .tabItem { Label("التذكيرات", systemImage: "bell") }.tag(1)
            NavigationStack { LibraryView().toolbar { projectsButton } }
                .tabItem { Label("المكتبة", systemImage: "square.stack") }.tag(2)
            NavigationStack { SettingsView() }
                .tabItem { Label("الإعدادات", systemImage: "gearshape") }.tag(3)
        }
        .onChange(of: tab) { _, _ in store.recorder.stop() }
        .onChange(of: store.selectedReminderID) { _, id in
            if id != nil { tab = 1 }
        }
        .tint(Theme.blue)
        .sheet(isPresented: $showingProjects) { ProjectsView() }
        .sheet(isPresented: $showingOnboarding) {
            OnboardingView(onComplete: {
                hasCompletedOnboarding = true
                showingOnboarding = false
            })
            .interactiveDismissDisabled(!hasCompletedOnboarding)
        }
        .onAppear {
            if !hasCompletedOnboarding {
                showingOnboarding = true
            }
        }
        .alert("تعذّر إتمام العملية", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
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
            else if phase == .inactive { store.recorder.stop() }
            else if phase == .background { store.suspend() }
        }
    }
    private var projectsButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("المشاريع", systemImage: "folder") { showingProjects = true }
                .disabled(store.isBusy || store.recorder.isRecording)
        }
    }
}

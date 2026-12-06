import SwiftUI
import UIKit

enum AppTab: Int, CaseIterable, Identifiable {
    case now = 0
    case reminders = 1
    case library = 2
    case settings = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .now: return "الآن"
        case .reminders: return "المواعيد"
        case .library: return "المكتبة"
        case .settings: return "الإعدادات"
        }
    }

    var symbol: String {
        switch self {
        case .now: return "waveform"
        case .reminders: return "calendar"
        case .library: return "books.vertical"
        case .settings: return "gearshape"
        }
    }

    var selectedSymbol: String {
        switch self {
        case .now: return "waveform"
        case .reminders: return "calendar"
        case .library: return "books.vertical.fill"
        case .settings: return "gearshape.fill"
        }
    }

    var accessibilityKey: String {
        switch self {
        case .now: return "now"
        case .reminders: return "reminders"
        case .library: return "library"
        case .settings: return "settings"
        }
    }
}

struct RootView: View {
    private enum Destination: String, Identifiable {
        case projects, onboarding
        var id: String { rawValue }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var tab: AppTab
    @State private var loadedTabs: Set<AppTab>
    @State private var destination: Destination?
    @State private var isKeyboardVisible = false
    @State private var nowPath = NavigationPath()
    @State private var remindersPath = NavigationPath()
    @State private var libraryPath = NavigationPath()
    @State private var settingsPath = NavigationPath()

    init() {
        var initialTab: AppTab = .now
        #if DEBUG
        if RedesignPreview.enabled {
            switch RedesignPreview.screen {
            case "reminders": initialTab = .reminders
            case "library": initialTab = .library
            case "settings": initialTab = .settings
            default: initialTab = .now
            }
        }
        #endif
        _tab = State(initialValue: initialTab)
        _loadedTabs = State(initialValue: [initialTab])
    }

    var body: some View {
        ZStack {
            ForEach(AppTab.allCases) { item in
                if loadedTabs.contains(item) {
                    tabContent(for: item)
                        .opacity(tab == item ? 1 : 0)
                        .allowsHitTesting(tab == item)
                        .accessibilityHidden(tab != item)
                        .zIndex(tab == item ? 1 : 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.action)
        .overlay(alignment: .bottom) {
            if !isKeyboardVisible {
                FloatingTabBar(
                    selection: Binding(
                        get: { tab },
                        set: { selectTab($0) }
                    ),
                    onReselect: { popToRoot($0) }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                isKeyboardVisible = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                isKeyboardVisible = false
            }
        }
        .onChange(of: tab) { _, _ in store.recorder.stop(.interrupted) }
        .onChange(of: store.selectedReminderID) { _, id in
            if id != nil { selectTab(.reminders) }
        }
        .sheet(item: $destination) { target in
            switch target {
            case .projects: ProjectsView()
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

    private func selectTab(_ next: AppTab) {
        loadedTabs.insert(next)
        tab = next
    }

    private func popToRoot(_ selected: AppTab) {
        let animation: Animation? = reduceMotion ? nil : .easeOut(duration: 0.2)
        switch selected {
        case .now where !nowPath.isEmpty:
            Haptics.playSelection()
            withAnimation(animation) { nowPath = NavigationPath() }
        case .reminders where !remindersPath.isEmpty:
            Haptics.playSelection()
            withAnimation(animation) { remindersPath = NavigationPath() }
        case .library where !libraryPath.isEmpty:
            Haptics.playSelection()
            withAnimation(animation) { libraryPath = NavigationPath() }
        case .settings where !settingsPath.isEmpty:
            Haptics.playSelection()
            withAnimation(animation) { settingsPath = NavigationPath() }
        default:
            break
        }
    }

    @ViewBuilder
    private func tabContent(for item: AppTab) -> some View {
        switch item {
        case .now:
            NavigationStack(path: $nowPath) {
                HomeView(onShowReminders: { selectTab(.reminders) })
                    .toolbar { projectsToolbarButton }
            }
        case .reminders:
            NavigationStack(path: $remindersPath) {
                RemindersView()
                    .toolbar { projectsToolbarButton }
            }
        case .library:
            NavigationStack(path: $libraryPath) {
                LibraryView()
                    .toolbar { projectsToolbarButton }
            }
        case .settings:
            NavigationStack(path: $settingsPath) {
                SettingsView()
            }
        }
    }

    private var projectsToolbarButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("المشاريع", systemImage: "folder") { destination = .projects }
                .disabled(store.isBusy || store.recorder.isRecording)
        }
    }
}

struct FloatingTabBar: View {
    @Binding var selection: AppTab
    var onReselect: ((AppTab) -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var indicatorNamespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { item in
                let isSelected = selection == item
                Button {
                    if selection != item {
                        Haptics.playSelection()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.84)) {
                            selection = item
                        }
                    } else {
                        onReselect?(item)
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: isSelected ? item.selectedSymbol : item.symbol)
                            .symbolVariant(.none)
                            .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                            .frame(height: 22)
                        Text(item.title)
                            .font(.caption2.weight(isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(isSelected ? Theme.action : Theme.secondaryInk)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 4)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Theme.action.opacity(colorScheme == .dark ? 0.18 : 0.11))
                                .matchedGeometryEffect(id: "floatingTabBar.activePill", in: indicatorNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier("tab.\(item.accessibilityKey)")
            }
        }
        .padding(5)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .modifier(FloatingTabBarSurfaceModifier(colorScheme: colorScheme))
    }
}

private struct FloatingTabBarSurfaceModifier: ViewModifier {
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(Theme.surface.opacity(colorScheme == .dark ? 0.86 : 0.90), in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(Theme.border.opacity(0.7), lineWidth: 0.75)
                }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.09), radius: 14, x: 0, y: 4)
        }
    }
}

# Handoff Report: R-17 First-Launch Onboarding Sheet and Permission Priming

## 1. Observation

### Codebase & Architectural State
1. **Entry Point & Layout Configuration (`Musaidi/App/MusaidiApp.swift:20-33`)**:
   - `MusaidiApp` wraps `RootView()` inside `WindowGroup` with the following environment setup:
     ```swift
     RootView().environment(store).modelContainer(container)
         .preferredColorScheme((AppAppearance(rawValue: appearance) ?? .system).colorScheme)
         .environment(\.layoutDirection, .rightToLeft)
         .environment(\.locale, Theme.locale)
         .environment(\.calendar, Calendar(identifier: .gregorian))
     ```
   - This ensures that any modal sheet presented by `RootView` automatically inherits RTL direction (`.rightToLeft`), Arabic locale (`Theme.locale`), and color scheme.

2. **Root View Architecture (`Musaidi/Views/RootView.swift:1-48`)**:
   - `RootView` manages a 4-tab `TabView` (`HomeView`, `RemindersView`, `LibraryView`, `SettingsView`).
   - Line 8: `@State private var showingProjects = false`
   - Line 25: `.sheet(isPresented: $showingProjects) { ProjectsView() }`
   - Line 34: `.task { await store.activate() }`
   - Line 35-39: observes `scenePhase` for `.active`, `.inactive`, and `.background`.
   - There is currently no `@AppStorage("hasCompletedOnboarding")` or first-run presentation logic.

3. **Existing Permission Calls & Gap Analysis (`PROJECT_REVIEW.md:386, 412-415`)**:
   - UX Gap `UX-W3`: "No first-run onboarding tour; permissions requested just-in-time without education."
   - Microphone: In `Musaidi/Services/AudioRecorder.swift:38`, `permission()` calls `await AVAudioApplication.requestRecordPermission()`. In `Musaidi/Services/AppStore.swift:245-250`, when the user taps recording for the first time without prior permission, the system dialog appears without explanatory context. If denied, it posts an error alert offering to open Settings.
   - Notifications: In `Musaidi/Services/NotificationService.swift:79-82`, when scheduling a reminder, if `status == .notDetermined`, it calls `center.requestAuthorization(options: [.alert, .sound, .badge])` just-in-time.

4. **Design System Tokens & Accessibility Tokens (`Musaidi/Views/Theme.swift:31-69, 192-243`)**:
   - Color tokens: `Theme.action` (adaptive petrol teal/neon cyan, WCAG AAA compliant), `Theme.onAction` (white / deep charcoal contrast foreground), `Theme.background` (`#F0F5F7` / `#101D24`), `Theme.surface` (`#FFFFFF` / `#1B2B34`), `Theme.border` (`#D9E5EA` / `#344A57`), `Theme.ink` (`#19353E` / `#E5F0F3`), `Theme.success` (`#23734F` / `#80D6A7`), `Theme.warning` (`#985000` / `#FFC06E`), `Theme.cardShadow`.
   - Modifiers: `.musaidiCard()`, `.musaidiTouchTarget(minHeight: 44)`, `.musaidiSheetStyle()`.
   - Typography & Scaling: `@ScaledMetric` and `@Environment(\.dynamicTypeSize)`.

5. **Feedback & Haptics Engine (`Musaidi/Services/Haptics.swift:101-112, 142-152, 237-269`)**:
   - `Haptics.playSuccess()` plays success haptic pattern and triggers `Earcons.playSuccess()`.
   - `Haptics.playSelection()` plays selection feedback.
   - `VoiceOverAnnouncement.broadcast("...")` and `VoiceOverAnnouncement.announce("...")` post accessible announcements via `AccessibilityNotification.Announcement`.

6. **Settings Integration Pattern (`Musaidi/Views/SettingsView.swift:137-151`)**:
   - `SettingsView` contains a section for "الميكروفون والإشعارات" with a button opening `UIApplication.openSettingsURLString`.
   - Adding a button to re-trigger the onboarding sheet here allows users and reviewers to view the tour at any time without clearing `UserDefaults`.

7. **Project Generator Integration (`scripts/generate_project.py:29`)**:
   - Line 29:
     ```python
     app_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'Musaidi').rglob('*.swift'))
     ```
   - Any new `.swift` file added anywhere under `Musaidi/` (e.g., `Musaidi/Views/OnboardingView.swift`) is automatically detected, compiled, and added to `PBXBuildFile` references by running `python3 scripts/generate_project.py`.

8. **Test Suite Baseline**:
   - Running `bash scripts/test_core.sh` verified 186 unit tests across 20 suites pass cleanly in 0.44s.

---

## 2. Logic Chain

1. **First-Launch Detection**:
   - By declaring `@AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false` in `RootView`, SwiftUI reads and persists the first-run flag in `UserDefaults.standard`.
   - On the first app launch, `hasCompletedOnboarding` defaults to `false`.
   - In `.onAppear` (or `.task`) of `RootView`:
     ```swift
     if !hasCompletedOnboarding {
         showingOnboarding = true
     }
     ```
     This triggers the sheet presentation smoothly once `RootView` is in the window hierarchy.

2. **Modal Sheet vs. Full-Screen Presentation**:
   - Apple Human Interface Guidelines specify that feature tours and "What's New" introductions are best delivered via a card sheet (`.sheet`).
   - On iPhone, `.sheet` creates a modal card over the main UI; on iPad, it forms an adaptive centered sheet.
   - To prevent the user from accidentally dismissing the tour before reviewing or interacting, applying `.interactiveDismissDisabled(!hasCompletedOnboarding)` ensures the sheet cannot be swiped away on first launch.
   - When opened on-demand from `SettingsView` (where `hasCompletedOnboarding == true`), `.interactiveDismissDisabled(false)` allows the user to dismiss via standard swipe gesture or close button.

3. **Value Proposition & Content Design**:
   - Welcoming Header:
     - Badge icon: `waveform.circle.fill` in `Theme.action`.
     - Title: "مساعدك الصوتي الذكي" (Header trait).
     - Tagline: "لحفظ الأفكار والمهام بالعربية" (`Theme.action`).
     - Subtitle: "صُمم ليفهم كلامك الطبيعي ولهجاتك المحلية، ويحوّل صوتك إلى تذكيرات ومهام وملاحظات مرتّبة بكل خصوصية."
   - Four Highlights:
     1. تسجيل صوتي فوري بالعامية والفصحى (`waveform.and.mic`) — "تحدث بعفويتك وبأي لهجة عربية، وسيفهم مساعدي مقصدك ويرتبه فورًا."
     2. استخراج ذكي للملاحظات وقوائم المهام (`checklist`) — "تحويل الأفكار المطولة تلقائيًا إلى قوائم مهام منظمة وبنود قابلة للإتمام."
     3. خصوصية تامة وحفظ محلي أولاً (`lock.shield`) — "بياناتك وتسجيلاتك الصوتية تُحفظ على جهازك أولاً بأعلى معايير الأمان والخصوصية."
     4. فهم تعبيرات الوقت الطبيعية (`calendar.badge.clock`) — "يفهم تعبيراتك مثل «عقب العصر»، «بكرة الصبح»، أو «الخميس الجاي» ويضبط مواعيدك بدقة."

4. **Permission Priming Flow (Microphone & Notifications)**:
   - **Education BEFORE Prompt**: Before the iOS system alert appears, the onboarding sheet explicitly describes the benefit of granting access in Arabic.
   - **State Checking**:
     - Microphone status: `AVAudioSession.sharedInstance().recordPermission` returns `.undetermined`, `.granted`, or `.denied`.
     - Notification status: `UNUserNotificationCenter.current().notificationSettings().authorizationStatus` returns `.notDetermined`, `.authorized` / `.provisional` / `.ephemeral`, or `.denied`.
   - **Interactive Priming Controls**:
     - `.notDetermined`: Displays a dedicated action button (e.g., "السماح بالميكروفون", "تفعيل الإشعارات") styled with `Theme.action`.
     - `.granted`: Smoothly updates to a green badge (`Theme.success`) with `Image(systemName: "checkmark.circle.fill")` and text "مُفعّل".
     - `.denied`: Displays a pill button "فتح الإعدادات" (`Theme.warning`) linking to `UIApplication.openSettingsURLString`.
   - **Lifecycle Awareness**:
     - When the user taps "فتح الإعدادات", navigates to Settings, and returns to Musaidi, `scenePhase` transitions to `.active`. An `.onChange(of: scenePhase)` trigger refreshes permission statuses automatically, turning the badge green without requiring an app relaunch.
   - **Non-blocking Guarantee (HIG Rule)**:
     - In compliance with Apple HIG, permissions are NOT mandatory gates for app entry. The primary CTA "ابدأ استخدام مساعدي" remains enabled at all times, allowing the user to proceed even if permissions are deferred.

5. **Celebratory Completion Action ("ابدأ استخدام مساعدي")**:
   - Pinned at the bottom of the sheet with full width and minimum touch height (52 pt).
   - On tap:
     - `Haptics.playSuccess()` (fires success vibration + earcon).
     - `VoiceOverAnnouncement.announce("أهلاً بك في مساعدي، يمكنك الآن تسجيل أول فكرة")`.
     - Sets `hasCompletedOnboarding = true`.
     - Dismisses the sheet.

---

## 3. Caveats

1. **Simulator Limitations with Permissions**:
   - In iOS Simulator, physical Taptic Engine is simulated or unavailable, and microphone hardware may prompt once or rely on host Mac microphone permissions. The code handles this gracefully via `Haptics.isSupported` and standard `AVAudioApplication` APIs.
2. **Notification Authorization Timing in Background**:
   - `requestAuthorization` for notifications is an asynchronous call. If the user leaves the app during the dialog, the state refresh on `.scenePhase == .active` catches the updated status when returning.
3. **No Code Modification During Exploration**:
   - As an explorer, no project source code was modified. Concrete code snippets and instructions are provided for the implementation worker.

---

## 4. Conclusion & Concrete Implementation Plan

### Recommended File Placement
- Create: `Musaidi/Views/OnboardingView.swift`
- Modify: `Musaidi/Views/RootView.swift`
- Modify: `Musaidi/Views/SettingsView.swift` (to enable on-demand replay of the tour)

### Exact Implementation Code

#### File 1: `Musaidi/Views/OnboardingView.swift` (New File)
```swift
import SwiftUI
import AVFoundation
import UserNotifications
import MusaidiCore

struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false

    var onComplete: (() -> Void)? = nil

    @State private var micStatus: PermissionStatus = .notDetermined
    @State private var notificationStatus: PermissionStatus = .notDetermined

    enum PermissionStatus: Equatable {
        case notDetermined
        case granted
        case denied
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 28) {
                    headerSection
                    featuresSection
                    permissionsSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 20)
            }

            Divider()
                .overlay(Theme.border)

            bottomActionBar
        }
        .background(Theme.background.ignoresSafeArea())
        .task {
            await refreshPermissions()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await refreshPermissions() }
            }
        }
    }

    // MARK: - Header
    private var headerSection: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.action.opacity(0.12))
                    .frame(width: 76, height: 76)

                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(Theme.action)
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("مساعدك الصوتي الذكي")
                    .font(.title2.bold())
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("لحفظ الأفكار والمهام بالعربية")
                    .font(.headline)
                    .foregroundStyle(Theme.action)

                Text("صُمم ليفهم كلامك الطبيعي ولهجاتك المحلية، ويحوّل صوتك إلى تذكيرات ومهام وملاحظات مرتّبة بكل خصوصية.")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Feature Highlights
    private var featuresSection: some View {
        VStack(spacing: 16) {
            OnboardingFeatureRow(
                icon: "waveform.and.mic",
                title: "تسجيل صوتي فوري بالعامية والفصحى",
                description: "تحدث بعفويتك وبأي لهجة عربية، وسيفهم مساعدي مقصدك ويرتبه فورًا."
            )

            OnboardingFeatureRow(
                icon: "checklist",
                title: "استخراج ذكي للملاحظات وقوائم المهام",
                description: "تحويل الأفكار المطولة تلقائيًا إلى قوائم مهام منظمة وبنود قابلة للإتمام."
            )

            OnboardingFeatureRow(
                icon: "lock.shield",
                title: "خصوصية تامة وحفظ محلي أولاً",
                description: "بياناتك وتسجيلاتك الصوتية تُحفظ على جهازك أولاً بأعلى معايير الأمان والخصوصية."
            )

            OnboardingFeatureRow(
                icon: "calendar.badge.clock",
                title: "فهم تعبيرات الوقت الطبيعية",
                description: "يفهم تعبيراتك مثل «عقب العصر»، «بكرة الصبح»، أو «الخميس الجاي» ويضبط مواعيدك بدقة."
            )
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(Theme.surface)
                .shadow(color: Theme.cardShadow, radius: 8, x: 0, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Theme.border, lineWidth: 0.5)
        }
    }

    // MARK: - Permission Priming
    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("أذونات لتجربة متكاملة")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("توضيح مسبق قبل طلب إذن النظام، نطلب فقط ما يلزم لتسجيل صوتك وتنبيهك.")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                    .lineSpacing(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 12) {
                permissionRow(
                    icon: "mic.fill",
                    title: "الميكروفون",
                    description: "لتسجيل أفكارك وملاحظاتك بصوتك.",
                    status: micStatus,
                    actionTitle: "السماح بالميكروفون",
                    onRequest: { await requestMicPermission() }
                )

                Divider()
                    .overlay(Theme.border.opacity(0.6))

                permissionRow(
                    icon: "bell.fill",
                    title: "التنبيهات والإشعارات",
                    description: "لتنبيهك بمواعيد التذكيرات وقوائم المهام بدقة.",
                    status: notificationStatus,
                    actionTitle: "تفعيل الإشعارات",
                    onRequest: { await requestNotificationPermission() }
                )
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 20)
                    .fill(Theme.surface)
                    .shadow(color: Theme.cardShadow, radius: 8, x: 0, y: 2)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(Theme.border, lineWidth: 0.5)
            }
        }
    }

    // MARK: - Permission Row Helper
    @ViewBuilder
    private func permissionRow(
        icon: String,
        title: String,
        description: String,
        status: PermissionStatus,
        actionTitle: String,
        onRequest: @escaping () async -> Void
    ) -> some View {
        let isAccessibility = dynamicTypeSize.isAccessibilitySize

        let content = HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(Theme.action)
                .frame(width: 36, height: 36)
                .background(Theme.action.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.ink)

                Text(description)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isAccessibility {
                statusControl(status: status, actionTitle: actionTitle, onRequest: onRequest)
            }
        }

        if isAccessibility {
            VStack(alignment: .leading, spacing: 8) {
                content
                statusControl(status: status, actionTitle: actionTitle, onRequest: onRequest)
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private func statusControl(
        status: PermissionStatus,
        actionTitle: String,
        onRequest: @escaping () async -> Void
    ) -> some View {
        switch status {
        case .granted:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                Text("مُفعّل")
            }
            .font(.caption.bold())
            .foregroundStyle(Theme.success)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.success.opacity(0.12), in: Capsule())
            .accessibilityLabel("إذن مُفعّل")

        case .denied:
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape")
                    Text("فتح الإعدادات")
                }
                .font(.caption.bold())
                .foregroundStyle(Theme.warning)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.warning.opacity(0.12), in: Capsule())
            }
            .accessibilityLabel("الإذن مرفوض، انقر لفتح الإعدادات لتفعيله")

        case .notDetermined:
            Button {
                Task { await onRequest() }
            } label: {
                Text(actionTitle)
                    .font(.caption.bold())
                    .foregroundStyle(Theme.onAction)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.action, in: Capsule())
            }
            .accessibilityLabel("\(actionTitle)، طلب إذن النظام")
        }
    }

    // MARK: - Bottom Action Bar
    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            Button {
                completeOnboarding()
            } label: {
                HStack(spacing: 8) {
                    Text("ابدأ استخدام مساعدي")
                        .font(.headline.bold())
                    Image(systemName: "arrow.forward")
                        .font(.headline)
                }
                .foregroundStyle(Theme.onAction)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 52)
                .background(Theme.action, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: Theme.action.opacity(0.25), radius: 8, x: 0, y: 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .accessibilityLabel("ابدأ استخدام مساعدي، إكمال الجولة والدخول للتطبيق")
        }
        .background(Theme.surface)
    }

    private func completeOnboarding() {
        Haptics.playSuccess()
        VoiceOverAnnouncement.announce("أهلاً بك في مساعدي، يمكنك الآن تسجيل أول فكرة")
        hasCompletedOnboarding = true
        if let onComplete {
            onComplete()
        } else {
            dismiss()
        }
    }

    // MARK: - Permissions Logic
    @MainActor
    private func refreshPermissions() async {
        // 1. Microphone
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted:
            micStatus = .granted
        case .denied:
            micStatus = .denied
        case .undetermined:
            micStatus = .notDetermined
        @unknown default:
            micStatus = .notDetermined
        }

        // 2. Notifications
        let notifSettings = await UNUserNotificationCenter.current().notificationSettings()
        switch notifSettings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            notificationStatus = .granted
        case .denied:
            notificationStatus = .denied
        case .notDetermined:
            notificationStatus = .notDetermined
        @unknown default:
            notificationStatus = .notDetermined
        }
    }

    @MainActor
    private func requestMicPermission() async {
        _ = await AVAudioApplication.requestRecordPermission()
        await refreshPermissions()
        if micStatus == .granted {
            Haptics.playSelection()
        }
    }

    @MainActor
    private func requestNotificationPermission() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {}
        await refreshPermissions()
        if notificationStatus == .granted {
            Haptics.playSelection()
        }
    }
}

// MARK: - Feature Highlight Row Component
private struct OnboardingFeatureRow: View {
    let icon: String
    let title: String
    let description: String

    @ScaledMetric(relativeTo: .headline) private var iconBoxSize: CGFloat = 42
    @ScaledMetric(relativeTo: .headline) private var cornerRadius: CGFloat = 12

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(Theme.action)
                .frame(width: iconBoxSize, height: iconBoxSize)
                .background(Theme.action.opacity(0.10), in: RoundedRectangle(cornerRadius: cornerRadius))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.ink)

                Text(description)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(description)")
    }
}
```

#### File 2: `Musaidi/Views/RootView.swift` Modification
Add `@AppStorage` and `@State private var showingOnboarding = false`:
```swift
struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    @State private var showingOnboarding = false
    @State private var tab = 0
    @State private var showingProjects = false

    var body: some View {
        TabView(selection: $tab) {
            ...
        }
        ...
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
        ...
```

#### File 3: `Musaidi/Views/SettingsView.swift` Modification
Add tour re-launch button in Section "الميكروفون والإشعارات":
```swift
@State private var showingOnboarding = false
...
Section {
    Button {
        showingOnboarding = true
    } label: {
        Label("جولة في الميزات والأذونات", systemImage: "sparkles")
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    Button {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    } label: {
        Label("فتح إعدادات التطبيق", systemImage: "slider.horizontal.3")
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
} header: {
    Text("الميكروفون والإشعارات")
} footer: {
    Text("يمكنك إعادة مراجعة مزايا التطبيق أو تعديل أذونات النظام في أي وقت.")
}.listRowBackground(Theme.surface)
.sheet(isPresented: $showingOnboarding) {
    OnboardingView()
}
```

---

## 5. Verification Method

To independently verify the implementation:

1. **Verify Project File Inclusion**:
   Execute:
   ```bash
   python3 scripts/generate_project.py
   ```
   **Expected output**:
   `Generated 26 app sources and 8 test sources.` (Incrementing from 25 to 26 app sources). Exit code 0.

2. **Verify Core & Suite Regression**:
   Execute:
   ```bash
   bash scripts/test_core.sh
   ```
   **Expected output**:
   All 186 unit tests across 20 test suites pass cleanly.

3. **Verify Onboarding & Permissions Behavior**:
   - First launch verification: When `hasCompletedOnboarding` is false, `OnboardingView` is automatically presented upon app start.
   - Interactive dismiss check: Swiping down on first launch does not dismiss the sheet (`.interactiveDismissDisabled(!hasCompletedOnboarding)`).
   - Permission priming:
     - Tapping "السماح بالميكروفون" invokes `AVAudioApplication.requestRecordPermission()`.
     - Tapping "تفعيل الإشعارات" invokes `UNUserNotificationCenter.requestAuthorization()`.
     - Granted permissions immediately reflect as green "مُفعّل" pills with checkmarks.
     - Denied permissions display "فتح الإعدادات" and navigate to iOS Settings.
   - Completion check:
     - Tapping "ابدأ استخدام مساعدي" plays `Haptics.playSuccess()` and audio earcon, updates `hasCompletedOnboarding = true`, and dismisses the sheet.
     - Successive app launches go straight to `RootView` without displaying the sheet.
   - Settings re-entry check:
     - In `SettingsView`, tapping "جولة في الميزات والأذونات" opens the sheet, and since onboarding is already completed, the user can dismiss it at will.

import SwiftUI
import SwiftData
import MusaidiCore

struct RemindersView: View {
    enum AlertFilter: String, CaseIterable, Identifiable {
        case all = "كل المواعيد"
        case reminders = "إشعارات"
        case alarms = "المنبّهات"
        var id: String { rawValue }
    }

    @Environment(AppStore.self) private var store
    @Query(sort: \SavedItem.due) private var items: [SavedItem]
    @Query(sort: \Project.name) private var projects: [Project]

    @State private var finished = false
    @State private var alertFilter: AlertFilter = .all
    @State private var searchText = ""
    @State private var selectedProject: String? = nil
    @State private var itemToDelete: SavedItem?
    @State private var confirmingDelete = false
    @State private var snoozingItem: SavedItem?
    @State private var selectedItemForDetail: SavedItem?

    private var isSearching: Bool {
        !searchText.trimmed.isEmpty
    }

    private var hasActiveFilters: Bool { alertFilter != .all || selectedProject != nil }

    private var filterSummary: String {
        var labels: [String] = []
        if alertFilter != .all { labels.append(alertFilter.rawValue) }
        if let selectedProject { labels.append(selectedProject.isEmpty ? "بدون مشروع" : selectedProject) }
        return labels.joined(separator: " · ")
    }

    private func clearFilters() { alertFilter = .all; selectedProject = nil }

    private var filterMenu: some View {
        Menu {
            Picker("طريقة التنبيه", selection: $alertFilter) {
                ForEach(AlertFilter.allCases) { filter in Text(filter.rawValue).tag(filter) }
            }
            Picker("المشروع", selection: $selectedProject) {
                Text("كل المشاريع").tag(nil as String?)
                Text("بدون مشروع").tag("" as String?)
                ForEach(projects) { project in Text(project.name).tag(project.name as String?) }
            }
            if hasActiveFilters {
                Button("مسح التصفية", systemImage: "xmark") { clearFilters() }
            }
        } label: {
            Label("تصفية", systemImage: hasActiveFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        }
        .musaidiTouchTarget()
        .accessibilityLabel("تصفية المواعيد")
        .accessibilityValue(hasActiveFilters ? filterSummary : "كل طرق التنبيه والمشاريع")
    }

    private func reminders() -> [SavedItem] {
        items.filter { item in
            guard item.isReady, item.kind == .reminder, item.due != nil else { return false }
            let ended = item.completedAt != nil
            guard ended == finished else { return false }

            switch alertFilter {
            case .all: break
            case .reminders:
                guard item.alertType == .notification else { return false }
            case .alarms:
                guard item.alertType == .alarm else { return false }
            }

            if let selectedProject {
                if selectedProject.isEmpty {
                    guard item.project == nil || item.project?.isEmpty == true else { return false }
                } else {
                    guard item.project == selectedProject else { return false }
                }
            }

            guard matchesArabicQuery(
                title: item.title,
                transcript: item.transcript + "\n" + (item.notes ?? ""),
                project: item.project,
                kindLabel: item.kind.label,
                query: searchText
            ) else { return false }

            return true
        }
    }

    private struct ReminderGroup: Identifiable {
        let title: String
        let items: [SavedItem]
        var id: String { title }
    }

    private func groupedReminders(now: Date) -> [ReminderGroup] {
        let visible = reminders()
        if finished { return [ReminderGroup(title: "مكتملة", items: visible)] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let groups = [
            ReminderGroup(title: "متأخر", items: visible.filter { ($0.due ?? .distantFuture) < now }),
            ReminderGroup(title: "اليوم", items: visible.filter {
                guard let due = $0.due else { return false }
                return due >= now && calendar.isDate(due, inSameDayAs: now)
            }),
            ReminderGroup(title: "القادم", items: visible.filter {
                guard let due = $0.due else { return false }
                return due >= now && !calendar.isDate(due, inSameDayAs: now)
            })
        ]
        return groups.filter { !$0.items.isEmpty }
    }

    var body: some View {
        let now = Date()
        let updates = [now] + items.filter { $0.isReady && $0.kind == .reminder && $0.completedAt == nil }
            .compactMap(\.due).filter { $0 > now }.sorted()
        TimelineView(.explicit(updates)) { context in
            let groups = groupedReminders(now: context.date)
            List {
                Picker("عرض التذكيرات", selection: $finished) {
                    Text("غير المكتملة").tag(false)
                    Text("المكتملة").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 2, trailing: 20))
                .listRowSeparator(.hidden)

                if hasActiveFilters {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(filterSummary).font(.subheadline).foregroundStyle(Theme.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("مسح") { clearFilters() }.font(.subheadline).musaidiTouchTarget()
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                if reminders().isEmpty {
                    if isSearching {
                        EmptyState(
                            title: "لا توجد نتائج",
                            message: "لم يتم العثور على نتائج تطابق '\(searchText)'",
                            symbol: "magnifyingglass"
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } else {
                        EmptyState(
                            title: hasActiveFilters ? "لا مواعيد تطابق التصفية" : finished ? "لا مواعيد مكتملة" : "لا مواعيد غير مكتملة",
                            message: hasActiveFilters
                                ? "غيّر التصفية أو امسحها لعرض بقية المواعيد."
                                : "أضف تذكيرًا بصوتك أو بالكتابة من تبويب الآن.",
                            symbol: "bell"
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                } else {
                    ForEach(groups) { group in
                        Section {
                    ForEach(group.items) { item in
                        ItemRow(item: item, onSelect: {
                            selectedItemForDetail = item
                        })
                            .listRowBackground(Theme.background)
                            .listRowInsets(Theme.rowInsets)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if !finished && item.completedAt == nil {
                                    Button {
                                        withAnimation { store.complete(item) }
                                    } label: {
                                        Label("إتمام", systemImage: "checkmark.circle.fill")
                                    }
                                    .tint(Theme.success)
                                    .accessibilityLabel("إتمام \(item.title)")
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    itemToDelete = item
                                    confirmingDelete = true
                                } label: {
                                    Label("حذف", systemImage: "trash.fill")
                                }
                                .accessibilityLabel("حذف \(item.title)")

                                if !finished && item.completedAt == nil {
                                    Button {
                                        snoozingItem = item
                                    } label: {
                                        Label("تأجيل", systemImage: "clock.arrow.circlepath")
                                    }
                                    .tint(Theme.warning)
                                    .accessibilityLabel("تأجيل \(item.title)")
                                }
                            }
                    }
                        } header: {
                Text(group.title).foregroundStyle(Theme.secondaryInk)
            }
                    }
                }
            }
            .listStyle(.plain)
            .contentMargins(.bottom, 84, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .listRowSeparatorTint(Theme.border)
            .headerProminence(.increased)
            .textCase(nil)
        }
        .navigationTitle("المواعيد")
        .toolbar { ToolbarItem(placement: .topBarLeading) { filterMenu } }
        .toolbarBackground(Theme.background, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let message = store.alertIssueMessage {
                AlertIssueBanner(message: message,
                                 offersSettings: store.alertIssueOffersSettings,
                                 onDismiss: store.dismissAlertIssue)
            }
        }
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: "ابحث في التذكيرات..."
        )
        .confirmationDialog("حذف «\(itemToDelete?.title ?? "")»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) {
                if let itemToDelete {
                    store.deleteCapture(id: itemToDelete.id)
                }
                itemToDelete = nil
            }
            Button("إلغاء", role: .cancel) { itemToDelete = nil }
        } message: {
            Text("سيُلغى إشعار التذكير ويُحذف التسجيل المحلي المرتبط به.")
        }
        .sheet(item: $snoozingItem) { item in
            CustomSnoozeSheet(item: item)
        }
        .sheet(item: $selectedItemForDetail) { item in
            NavigationStack {
                ItemDetailView(item: item)
            }
        }
        .onChange(of: store.selectedReminderID, initial: true) { _, id in
            if let id, let item = items.first(where: { $0.id == id }) {
                if item.completedAt != nil {
                    finished = true
                }
                selectedItemForDetail = item
                store.selectedReminderID = nil
            }
        }
    }
}

import SwiftUI
import SwiftData
import MusaidiCore

struct RemindersView: View {
    @Environment(AppStore.self) private var store
    @Query(sort: \SavedItem.due) private var items: [SavedItem]
    @Query(sort: \Project.name) private var projects: [Project]

    @State private var finished = false
    @State private var searchText = ""
    @State private var selectedProject: String? = nil
    @State private var itemToDelete: SavedItem?
    @State private var confirmingDelete = false
    @State private var snoozingItem: SavedItem?
    @State private var snoozeDate = Date().addingTimeInterval(3600)
    @State private var selectedItemForDetail: SavedItem?

    private var isSearching: Bool {
        !searchText.trimmed.isEmpty
    }

    private func reminders() -> [SavedItem] {
        items.filter { item in
            guard item.isReady, item.kind == .reminder, item.due != nil else { return false }
            let ended = item.completedAt != nil
            guard ended == finished else { return false }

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

    var body: some View {
        let now = Date()
        let updates = [now] + items.filter { $0.isReady && $0.kind == .reminder && $0.completedAt == nil }
            .compactMap(\.due).filter { $0 > now }.sorted()
        TimelineView(.explicit(updates)) { _ in
            List {
                Picker("عرض التذكيرات", selection: $finished) {
                    Text("غير المكتملة").tag(false)
                    Text("المنتهية").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                if !projects.isEmpty {
                    projectFilterSection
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
                            title: finished ? "لا تذكيرات منتهية" : "ما عندك تذكيرات غير مكتملة",
                            message: selectedProject != nil
                                ? "لا توجد تذكيرات لهذا المشروع حاليًا."
                                : "أضف تذكيرًا بصوتك أو بالكتابة من الرئيسية.",
                            symbol: "bell"
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                } else {
                    ForEach(reminders()) { item in
                        ItemRow(item: item, onSelect: {
                            selectedItemForDetail = item
                        })
                            .listRowBackground(Theme.surface)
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
                                        snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
                                        snoozingItem = item
                                    } label: {
                                        Label("تأجيل", systemImage: "clock.arrow.circlepath")
                                    }
                                    .tint(Theme.warning)
                                    .accessibilityLabel("تأجيل \(item.title)")
                                }
                            }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .listRowSeparatorTint(Theme.border)
        }
        .navigationTitle("التذكيرات")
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
            snoozeSheet(for: item)
        }
        .sheet(item: $selectedItemForDetail) { item in
            NavigationStack {
                ItemDetailView(item: item)
            }
        }
        .onChange(of: store.selectedReminderID) { _, id in
            if let id, let item = items.first(where: { $0.id == id }) {
                if item.completedAt != nil {
                    finished = true
                }
                selectedItemForDetail = item
                store.selectedReminderID = nil
            }
        }
    }

    private var projectFilterSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "كل المشاريع",
                    isSelected: selectedProject == nil
                ) {
                    selectedProject = nil
                }

                FilterChip(
                    title: "بدون مشروع",
                    isSelected: selectedProject == ""
                ) {
                    selectedProject = selectedProject == "" ? nil : ""
                }

                ForEach(projects) { project in
                    FilterChip(
                        title: project.name,
                        isSelected: selectedProject == project.name
                    ) {
                        selectedProject = selectedProject == project.name ? nil : project.name
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func snoozeSheet(for item: SavedItem) -> some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("الموعد الجديد", selection: $snoozeDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Theme.locale)

                    Button("تأجيل التذكير") {
                        Haptics.playSelection()
                        Task {
                            var draft = item.draft
                            draft.due = snoozeDate
                            if await store.save(id: item.id, draft: draft) {
                                snoozingItem = nil
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(store.isBusy || snoozeDate <= Date())

                    if let error = store.errorMessage {
                        Text(error).foregroundStyle(.red)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .musaidiSheetStyle()
            .listRowSeparatorTint(Theme.border)
            .navigationTitle("تأجيل")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") { snoozingItem = nil }
                        .disabled(store.isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(store.isSaving)
    }
}

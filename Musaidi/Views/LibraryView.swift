import SwiftUI
import SwiftData
import MusaidiCore

struct LibraryView: View {
    @Environment(AppStore.self) private var store
    @Query(sort: \SavedItem.createdAt, order: .reverse) private var items: [SavedItem]
    @Query(sort: \Project.name) private var projects: [Project]

    @State private var kind: ItemKind? = nil
    @State private var searchText = ""
    @State private var selectedProject: String? = nil
    @State private var itemToDelete: SavedItem?
    @State private var confirmingDelete = false
    @State private var editingItem: SavedItem?
    @State private var selectedItemForDetail: SavedItem?

    private var isSearching: Bool {
        !searchText.trimmed.isEmpty
    }

    private var filtered: [SavedItem] {
        items.filter { item in
            guard item.isReady, item.kind != .reminder else { return false }
            if let kind, item.kind != kind { return false }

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
        let grouped = Dictionary(grouping: filtered, by: { $0.project ?? "" })
        let groups = grouped.keys.filter { !$0.isEmpty }.sorted()

        List {
            Picker("عرض", selection: $kind) {
                Text("الكل").tag(Optional<ItemKind>.none)
                Text("أفكار").tag(Optional(ItemKind.idea))
                Text("ملاحظات").tag(Optional(ItemKind.note))
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
            .listRowSeparator(.hidden)

            if !projects.isEmpty {
                ProjectFilterBar(projects: projects, selectedProject: $selectedProject)
            }

            if filtered.isEmpty {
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
                        title: kind == .idea ? "مساحة لأفكارك" : "أفكارك وملاحظاتك في مكان واحد",
                        message: selectedProject != nil
                            ? "لا توجد عناصر لهذا المشروع في هذا القسم."
                            : "أضف عنصرًا من تبويب الآن، ثم اربطه بمشروع إذا أحببت.",
                        symbol: kind?.symbol ?? "books.vertical"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                if let unassigned = grouped[""], !unassigned.isEmpty {
                    Section {
                        ForEach(unassigned) { item in
                            libraryRow(for: item)
                        }
                    } header: {
                Text("بدون مشروع").foregroundStyle(Theme.secondaryInk)
            }
                }

                ForEach(groups, id: \.self) { group in
                    if let groupItems = grouped[group], !groupItems.isEmpty {
                        Section {
                            ForEach(groupItems) { item in
                                libraryRow(for: item)
                            }
                        } header: {
                Text(group).foregroundStyle(Theme.secondaryInk)
            }
                    }
                }
            }
        }
        .listStyle(.plain)
        .contentMargins(.bottom, 84, for: .scrollContent)
        .headerProminence(.increased)
        .textCase(nil)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .listRowSeparatorTint(Theme.border)
        .navigationTitle("المكتبة")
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
            prompt: "ابحث في الملاحظات والمكتبة..."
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
            Text("سيُحذف العنصر نهائيًا والتسجيل المحلي المرتبط به.")
        }
        .sheet(item: $editingItem) { item in
            ItemEditor(id: item.id, draft: item.draft)
        }
        .sheet(item: $selectedItemForDetail) { item in
            NavigationStack {
                ItemDetailView(item: item)
            }
        }
    }

    @ViewBuilder
    private func libraryRow(for item: SavedItem) -> some View {
        ItemRow(item: item, onSelect: {
            selectedItemForDetail = item
        })
            .listRowBackground(Theme.background)
            .listRowInsets(Theme.rowInsets)
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                Button {
                    editingItem = item
                } label: {
                    Label("تعديل", systemImage: "pencil")
                }
                .tint(Theme.action)
                .accessibilityLabel("تعديل \(item.title)")
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) {
                    itemToDelete = item
                    confirmingDelete = true
                } label: {
                    Label("حذف", systemImage: "trash.fill")
                }
                .accessibilityLabel("حذف \(item.title)")
            }
    }
}

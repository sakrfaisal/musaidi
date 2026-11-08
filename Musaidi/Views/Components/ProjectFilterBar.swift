import SwiftUI
import SwiftData

/// A reusable horizontal project filter chip row with VoiceOver accessibility and Arabic RTL support.
struct ProjectFilterBar: View {
    let projects: [Project]
    @Binding var selectedProject: String?
    var onSelect: ((String?) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "كل المشاريع",
                    isSelected: selectedProject == nil
                ) {
                    selectedProject = nil
                    onSelect?(nil)
                }
                .accessibilityLabel("كل المشاريع")
                .accessibilityAddTraits(selectedProject == nil ? [.isSelected] : [])
                .accessibilityHint("عرض جميع العناصر دون تصفية")

                FilterChip(
                    title: "بدون مشروع",
                    isSelected: selectedProject == ""
                ) {
                    let next = selectedProject == "" ? nil : ""
                    selectedProject = next
                    onSelect?(next)
                }
                .accessibilityLabel("بدون مشروع")
                .accessibilityAddTraits(selectedProject == "" ? [.isSelected] : [])
                .accessibilityHint("عرض العناصر غير المرتبطة بمشروع")

                ForEach(projects) { project in
                    FilterChip(
                        title: project.name,
                        isSelected: selectedProject == project.name
                    ) {
                        let next = selectedProject == project.name ? nil : project.name
                        selectedProject = next
                        onSelect?(next)
                    }
                    .accessibilityLabel(project.name)
                    .accessibilityAddTraits(selectedProject == project.name ? [.isSelected] : [])
                    .accessibilityHint("تصفية العناصر حسب مشروع \(project.name)")
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("تصفية المشاريع")
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

import SwiftUI

/// The grouped page list of the main window, with small badges on pages that
/// need the user's attention.
struct MainSidebarView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: SoftwareUpdateController
    @Binding var selection: MainSection
    let sections: [MainSection]

    var body: some View {
        List(selection: optionalSelection) {
            ForEach(MainSection.Group.allCases, id: \.self) { group in
                let items = sections.filter { $0.group == group }
                if group == .none {
                    ForEach(items) { row($0) }
                } else if !items.isEmpty {
                    Section(group.rawValue) {
                        ForEach(items) { row($0) }
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var optionalSelection: Binding<MainSection?> {
        Binding(get: { selection }, set: { if let section = $0 { selection = section } })
    }

    private func row(_ section: MainSection) -> some View {
        Label(section.title, systemImage: section.systemImage)
            .badge(badge(for: section))
            .tag(section)
    }

    /// A count of things needing attention on that page, or zero for none.
    private func badge(for section: MainSection) -> Int {
        switch section {
        case .permissions:
            PermissionPresentation.missingRequiredCount(for: model.permissionStatus)
        case .customGestures:
            model.gestureSettings.customGestures.filter {
                CustomGesturesSettingsView.status(for: $0).text == "Needs Retest"
            }.count
        case .updates:
            SoftwareUpdatePresentation.menuItemTitle(for: updates.state) == nil ? 0 : 1
        default:
            0
        }
    }
}

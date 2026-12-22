import KeyFlowCore
import SwiftUI

/// Shortcuts: one searchable list of shortcuts, each expanding in place into
/// its editor. Only one row is expanded at a time, so at most one shortcut
/// recorder exists, as before.
struct MappingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var list: ShortcutListState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `initiallyExpandedMappingID` opens one shortcut's editor and
    /// `initialSearchText` starts a search on first display.
    init(initiallyExpandedMappingID: UUID? = nil, initialSearchText: String = "") {
        _list = State(
            initialValue: ShortcutListState(searchText: initialSearchText, expandedID: initiallyExpandedMappingID))
    }

    private var shortcuts: [Mapping] {
        model.mappings.filter { $0.trigger.kind.isKeyboardFamily }
    }

    var body: some View {
        Group {
            if shortcuts.isEmpty {
                ContentUnavailableView {
                    Label("No Shortcuts Yet", systemImage: "keyboard")
                } description: {
                    Text("Open any app with a keyboard shortcut.")
                } actions: {
                    Button("Add Shortcut", action: addShortcut)
                        .buttonStyle(.borderedProminent)
                }
                .navigationTitle("Shortcuts")
            } else {
                shortcutList
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: addShortcut) {
                    Label("Add Shortcut", systemImage: "plus")
                }
                .help("Add Shortcut")
            }
        }
        .onChange(of: selection) { previous, selection in
            let visibleIDs = visibleShortcuts.map(\.id)
            withAnimation(KFMotion.animation(reduceMotion: reduceMotion)) {
                list.follow(selection, from: previous, visibleIDs: visibleIDs)
            }
        }
    }

    private var shortcutList: some View {
        let visible = visibleShortcuts
        let conflicts = model.conflictingMappingIDs
        return SettingsPage("Shortcuts") {
            if !visible.isEmpty {
                SettingsSection(
                    footer: "Shortcuts open apps. Each needs ⌘, ⌃, or ⌥; F1–F20 can be used alone."
                ) {
                    ForEach(visible) { mapping in
                        row(for: mapping, hasConflict: conflicts.contains(mapping.id))
                    }
                }
            }
        }
        .overlay {
            if visible.isEmpty { ContentUnavailableView.search(text: list.searchText) }
        }
        .searchable(text: searchText, placement: .toolbar, prompt: "Search Shortcuts")
    }

    private var selection: ShortcutListState.Selection {
        .init(selectedID: model.selectedMappingID, listedIDs: shortcuts.map(\.id))
    }

    private var visibleShortcuts: [Mapping] {
        list.visible(in: shortcuts, content: searchContent)
    }

    private var searchText: Binding<String> {
        Binding(
            get: { list.searchText },
            set: { list.search(for: $0, in: shortcuts, content: searchContent) }
        )
    }

    private var searchContent: (Mapping) -> ShortcutSearchContent {
        let conflicts = model.conflictingMappingIDs
        return { ShortcutSearchContent(mapping: $0, hasConflict: conflicts.contains($0.id)) }
    }

    private func row(for mapping: Mapping, hasConflict: Bool) -> some View {
        ShortcutListRow(
            mapping: mapping,
            application: ApplicationSelectionCache.shared.selection(for: mapping.action.value),
            hasConflict: hasConflict,
            isExpanded: list.expandedID == mapping.id,
            onToggleExpanded: { toggle(mapping.id) },
            isEnabled: Binding(
                get: { mapping.isEnabled },
                set: { value in model.updateMapping(id: mapping.id) { $0.isEnabled = value } }
            )
        )
        .contextMenu {
            Button("Duplicate") { model.duplicateMapping(id: mapping.id) }
            Divider()
            Button("Delete Shortcut", role: .destructive) { model.deleteMapping(id: mapping.id) }
        }
    }

    private func toggle(_ id: UUID) {
        withAnimation(KFMotion.animation(reduceMotion: reduceMotion)) { list.toggle(id) }
    }

    private func addShortcut() {
        model.addKeyboardMapping()
        withAnimation(KFMotion.animation(reduceMotion: reduceMotion)) {
            list.showAdded(model.selectedMappingID)
        }
    }
}

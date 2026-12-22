import KeyFlowCore
import SwiftUI

/// Shortcuts: one searchable list of shortcuts in the user's own order, each
/// expanding in place into its editor. Only one row is expanded at a time, so
/// at most one shortcut recorder exists, as before.
struct MappingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var list: ShortcutListState
    @State private var drag = ShortcutDragState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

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
        let listedIDs = shortcuts.map(\.id)
        return SettingsPage("Shortcuts") {
            if !visible.isEmpty {
                SettingsSection(
                    footer: "Shortcut keys need ⌘, ⌃, ⌥, or ✦; F1–F20 work alone. A modifier key can also be tapped."
                ) {
                    ForEach(visible) { mapping in
                        row(
                            for: mapping,
                            hasConflict: conflicts.contains(mapping.id),
                            moves: canReorder
                                ? ShortcutListOrder.availableCommands(for: mapping.id, listedIDs: listedIDs) : []
                        )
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

    /// The user's order can change only while every shortcut is showing.
    private var canReorder: Bool {
        isEnabled && !list.isSearching && shortcuts.count > 1
    }

    private func row(for mapping: Mapping, hasConflict: Bool, moves: [ShortcutListMove]) -> some View {
        ShortcutListRow(
            mapping: mapping,
            application: ApplicationSelectionCache.shared.selection(for: mapping.action.value),
            hasConflict: hasConflict,
            isExpanded: list.expandedID == mapping.id,
            onToggleExpanded: { toggle(mapping.id) },
            isEnabled: Binding(
                get: { mapping.isEnabled },
                set: { value in model.updateMapping(id: mapping.id) { $0.isEnabled = value } }
            ),
            onDrag: canReorder ? { drag.begin(mapping.id) } : nil,
            availableMoves: moves,
            onMove: { move(mapping.id, $0) }
        )
        .modifier(ShortcutDropModifier(rowID: mapping.id, isEnabled: canReorder, drag: $drag, onMove: move))
        .contextMenu {
            Button("Duplicate") { model.duplicateMapping(id: mapping.id) }
            Divider()
            ForEach(ShortcutListMove.commands, id: \.self) { command in
                Button(command.title) { move(mapping.id, command) }
                    .disabled(!moves.contains(command))
            }
            Divider()
            Button("Delete Shortcut", role: .destructive) { model.deleteMapping(id: mapping.id) }
        }
    }

    private func toggle(_ id: UUID) {
        withAnimation(KFMotion.animation(reduceMotion: reduceMotion)) { list.toggle(id) }
    }

    /// Moves a shortcut and tells VoiceOver where it went.
    private func move(_ id: UUID, _ move: ShortcutListMove) {
        let moved = withAnimation(KFMotion.animation(reduceMotion: reduceMotion)) {
            model.moveMapping(id: id, move, among: shortcuts.map(\.id))
        }
        guard moved, let position = shortcuts.firstIndex(where: { $0.id == id }) else { return }
        AccessibilityNotification.Announcement("Moved to position \(position + 1) of \(shortcuts.count)").post()
    }

    private func addShortcut() {
        model.addKeyboardMapping()
        withAnimation(KFMotion.animation(reduceMotion: reduceMotion)) {
            list.showAdded(model.selectedMappingID)
        }
    }
}

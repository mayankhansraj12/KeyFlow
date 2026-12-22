import KeyFlowCore
import SwiftUI

/// Shortcuts: one list of app-launch shortcuts, each expanding in place into
/// its editor. Only one row is expanded at a time, so at most one shortcut
/// recorder exists, as before.
struct MappingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var expandedMappingID: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `initiallyExpandedMappingID` opens one shortcut's editor on first display.
    init(initiallyExpandedMappingID: UUID? = nil) {
        _expandedMappingID = State(initialValue: initiallyExpandedMappingID)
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
                SettingsPage("Shortcuts") {
                    SettingsSection(
                        footer: "Shortcuts open apps. Each needs ⌘, ⌃, or ⌥; F1–F20 can be used alone."
                    ) {
                        ForEach(shortcuts) { mapping in
                            row(for: mapping)
                        }
                    }
                }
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
        .onChange(of: model.selectedMappingID) { _, newValue in
            guard let newValue, shortcuts.contains(where: { $0.id == newValue }) else { return }
            expandedMappingID = newValue
        }
    }

    private func row(for mapping: Mapping) -> some View {
        let hasConflict = model.conflictingMappingIDs.contains(mapping.id)
        return ShortcutListRow(
            mapping: mapping,
            application: ApplicationSelectionCache.shared.selection(for: mapping.action.value),
            hasConflict: hasConflict,
            isExpanded: expandedMappingID == mapping.id,
            onToggleExpanded: { toggle(mapping.id) },
            isEnabled: Binding(
                get: { mapping.isEnabled },
                set: { value in model.updateMapping(id: mapping.id) { $0.isEnabled = value } }
            )
        )
        .contextMenu {
            Button("Delete Shortcut", role: .destructive) { model.deleteMapping(id: mapping.id) }
        }
    }

    private func toggle(_ id: UUID) {
        withAnimation(KFMotion.animation(reduceMotion: reduceMotion)) {
            expandedMappingID = expandedMappingID == id ? nil : id
        }
    }

    private func addShortcut() {
        model.addKeyboardMapping()
        withAnimation(KFMotion.animation(reduceMotion: reduceMotion)) {
            expandedMappingID = model.selectedMappingID
        }
    }
}

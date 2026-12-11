import Foundation
import KeyFlowCore

@MainActor
extension AppModel {
    /// The shortcut that runs `layout`, if one exists.
    func layoutShortcut(for layout: WindowLayout) -> Mapping? {
        mappings.first {
            $0.trigger.kind == .keyboard && $0.action.kind == .windowLayout && $0.action.value == layout.rawValue
        }
    }

    /// Records keys for `layout`, updating its shortcut or adding one turned on.
    func setLayoutShortcut(_ layout: WindowLayout, keyCode: UInt16, modifiers: ModifierKeys) {
        let id: UUID
        if let existing = layoutShortcut(for: layout) {
            id = existing.id
        } else {
            addKeyboardMapping()
            guard let created = selectedMappingID else { return }
            id = created
        }
        updateMapping(id: id) {
            $0.name = "Move Window: \(layout.displayName)"
            $0.action = ActionDefinition(kind: .windowLayout, value: layout.rawValue)
            $0.trigger = TriggerDefinition(kind: .keyboard, keyCode: keyCode, modifiers: modifiers)
            $0.isEnabled = true
        }
    }

    func removeLayoutShortcut(_ layout: WindowLayout) {
        guard let existing = layoutShortcut(for: layout) else { return }
        deleteMapping(id: existing.id)
    }

    /// Adds every recommended shortcut whose keys are free.
    func addRecommendedWindowShortcuts() {
        for (entry, outcome) in RecommendedWindowShortcuts.outcomes(for: mappings) where outcome == .willAdd {
            setLayoutShortcut(entry.layout, keyCode: entry.keyCode, modifiers: entry.modifiers)
        }
    }
}

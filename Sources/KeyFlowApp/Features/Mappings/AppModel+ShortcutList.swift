import Foundation
import KeyFlowCore

@MainActor
extension AppModel {
    /// Adds a copy right after the original and selects it. The copy is turned
    /// off, so it can neither conflict nor run until the user changes it.
    func duplicateMapping(id: UUID) {
        guard let index = mappings.firstIndex(where: { $0.id == id }) else { return }
        var copy = mappings[index]
        copy.id = UUID()
        copy.isEnabled = false
        copy.createdAt = .now
        copy.updatedAt = copy.createdAt
        mappings.insert(copy, at: index + 1)
        commitChanges()
        // A refused edit was rolled back, so there is nothing to select.
        if mappings.contains(where: { $0.id == copy.id }) { selectedMappingID = copy.id }
    }

    /// Moves a shortcut among `listedIDs`, the entries the list shows, and
    /// returns whether its place changed. A move that changes nothing is not
    /// an edit and saves nothing.
    @discardableResult
    func moveMapping(id: UUID, _ move: ShortcutListMove, among listedIDs: [UUID]) -> Bool {
        guard let reordered = ShortcutListOrder.moving(id, move, in: mappings, listedIDs: listedIDs) else {
            return false
        }
        mappings = reordered
        commitChanges()
        return mappings == reordered
    }
}

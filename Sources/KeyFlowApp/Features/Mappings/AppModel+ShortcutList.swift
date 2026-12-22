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
}

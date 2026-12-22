import Foundation
import KeyFlowCore

/// What the Shortcuts page shows: the search and the one expanded shortcut.
struct ShortcutListState: Equatable {
    /// The model's selection and the shortcuts it was made among.
    struct Selection: Equatable {
        let selectedID: UUID?
        let listedIDs: [UUID]
    }

    private(set) var searchText: String
    private(set) var expandedID: UUID?
    /// The shortcut opened during this search. It stays listed while it is
    /// edited, even when the edit means it no longer matches.
    private var keptID: UUID?

    init(searchText: String = "", expandedID: UUID? = nil) {
        self.searchText = searchText
        self.expandedID = expandedID
    }

    var isSearching: Bool { !ShortcutSearchQuery(searchText).isEmpty }

    /// The shortcuts that match the search, or all of them without one.
    func visible(in shortcuts: [Mapping], content: (Mapping) -> ShortcutSearchContent) -> [Mapping] {
        let query = ShortcutSearchQuery(searchText)
        guard !query.isEmpty else { return shortcuts }
        return shortcuts.filter { $0.id == keptID || query.matches(content($0)) }
    }

    mutating func search(for text: String, in shortcuts: [Mapping], content: (Mapping) -> ShortcutSearchContent) {
        guard text != searchText else { return }
        searchText = text
        keptID = nil
        keptID = visible(in: shortcuts, content: content).contains { $0.id == expandedID } ? expandedID : nil
    }

    mutating func toggle(_ id: UUID) {
        expandedID = expandedID == id ? nil : id
        keptID = expandedID
    }

    /// Clears the search and expands a shortcut that was just added.
    mutating func showAdded(_ id: UUID?) {
        searchText = ""
        expandedID = id
        keptID = nil
    }

    /// Expands the shortcut the model selected, clearing a search that hides it.
    /// Deleting a shortcut also moves the selection, which must not end a search.
    mutating func follow(_ selection: Selection, from previous: Selection, visibleIDs: [UUID]) {
        guard let id = selection.selectedID, id != previous.selectedID, selection.listedIDs.contains(id) else { return }
        if isSearching {
            guard Set(previous.listedIDs).isSubset(of: selection.listedIDs) else { return }
            if !visibleIDs.contains(id) { searchText = "" }
        }
        expandedID = id
        keptID = id
    }
}

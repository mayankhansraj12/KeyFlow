import Foundation
import KeyFlowCore

/// A change of one shortcut's place among the shortcuts the list shows.
enum ShortcutListMove: Hashable, Sendable {
    case up
    case down
    case toTop
    case toBottom
    case before(UUID)
    case after(UUID)

    /// The moves offered as commands, in menu order.
    static let commands: [ShortcutListMove] = [.up, .down, .toTop, .toBottom]

    var title: String {
        switch self {
        case .up: "Move Up"
        case .down: "Move Down"
        case .toTop: "Move to Top"
        case .toBottom: "Move to Bottom"
        case .before, .after: "Move"
        }
    }
}

/// The order of the shortcut list: the user's own arrangement, and the
/// tie-break between shortcuts on the same keys.
enum ShortcutListOrder {
    /// `mappings` with one listed shortcut moved, or nil when its place in the
    /// list doesn't change. The list shows only `listedIDs`; every other entry
    /// stays, and only the moved shortcut changes its place among the rest.
    static func moving(
        _ id: UUID,
        _ move: ShortcutListMove,
        in mappings: [Mapping],
        listedIDs: [UUID]
    ) -> [Mapping]? {
        let shown = Set(listedIDs)
        let listed = mappings.map(\.id).filter(shown.contains)
        guard let position = listed.firstIndex(of: id),
            let anchor = anchor(for: move, movingFrom: position, in: listed),
            let source = mappings.firstIndex(where: { $0.id == id })
        else { return nil }
        var result = mappings
        let moved = result.remove(at: source)
        guard let neighbour = result.firstIndex(where: { $0.id == anchor.id }) else { return nil }
        result.insert(moved, at: anchor.isAfter ? neighbour + 1 : neighbour)
        return result
    }

    /// The commands that would change this shortcut's place in the list.
    static func availableCommands(for id: UUID, listedIDs: [UUID]) -> [ShortcutListMove] {
        guard let position = listedIDs.firstIndex(of: id) else { return [] }
        return ShortcutListMove.commands.filter { anchor(for: $0, movingFrom: position, in: listedIDs) != nil }
    }

    /// The listed shortcut to land beside, or nil when the move changes nothing.
    private static func anchor(
        for move: ShortcutListMove,
        movingFrom position: Int,
        in listed: [UUID]
    ) -> (id: UUID, isAfter: Bool)? {
        let last = listed.count - 1
        switch move {
        case .up: return position > 0 ? (listed[position - 1], false) : nil
        case .toTop: return position > 0 ? (listed[0], false) : nil
        case .down: return position < last ? (listed[position + 1], true) : nil
        case .toBottom: return position < last ? (listed[last], true) : nil
        case let .before(id):
            guard let target = listed.firstIndex(of: id), target != position, target != position + 1 else { return nil }
            return (id, false)
        case let .after(id):
            guard let target = listed.firstIndex(of: id), target != position, target != position - 1 else { return nil }
            return (id, true)
        }
    }
}

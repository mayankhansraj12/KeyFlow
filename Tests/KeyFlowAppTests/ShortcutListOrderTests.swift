import Foundation
import KeyFlowCore
import Testing
import UniformTypeIdentifiers

@testable import KeyFlowApp

@Suite("Shortcut list order")
struct ShortcutListOrderTests {
    /// The order after moving `name`, or nil when the move changes nothing.
    private func moving(_ name: String, _ move: ShortcutListMove, in mappings: [Mapping]) throws -> String? {
        let id = try #require(mappings.first { $0.name == name }?.id)
        return ShortcutListOrder.moving(id, move, in: mappings, listedIDs: ShortcutListFixture.listedIDs(mappings))
            .map(ShortcutListFixture.names)
    }

    @Test("Commands move a shortcut among the shown ones and leave hidden entries in order")
    func commands() throws {
        let mappings = ShortcutListFixture.mappings("A g1 B g2 C")
        #expect(try moving("C", .up, in: mappings) == "A g1 C B g2")
        #expect(try moving("B", .up, in: mappings) == "B A g1 g2 C")
        #expect(try moving("A", .down, in: mappings) == "g1 B A g2 C")
        #expect(try moving("B", .down, in: mappings) == "A g1 g2 C B")
        #expect(try moving("C", .toTop, in: mappings) == "C A g1 B g2")
        #expect(try moving("A", .toBottom, in: mappings) == "g1 B g2 C A")
    }

    @Test("Hidden entries before the first and after the last shortcut stay there")
    func hiddenAtTheEnds() throws {
        let mappings = ShortcutListFixture.mappings("g1 A B g2")
        #expect(try moving("B", .toTop, in: mappings) == "g1 B A g2")
        #expect(try moving("A", .toBottom, in: mappings) == "g1 B A g2")
    }

    @Test("A drop lands directly beside the row it was dropped on")
    func drops() throws {
        let mappings = ShortcutListFixture.mappings("A g1 B g2 C")
        let ids = Dictionary(uniqueKeysWithValues: mappings.map { ($0.name, $0.id) })
        let first = try #require(ids["A"])
        let last = try #require(ids["C"])
        #expect(try moving("C", .before(first), in: mappings) == "C A g1 B g2")
        #expect(try moving("C", .after(first), in: mappings) == "A C g1 B g2")
        #expect(try moving("A", .before(last), in: mappings) == "g1 B g2 A C")
        #expect(try moving("A", .after(last), in: mappings) == "g1 B g2 C A")
    }

    @Test("Moves that keep the shown order change nothing, even with hidden entries between")
    func noOperation() throws {
        let mappings = ShortcutListFixture.mappings("A g1 B g2 C")
        let ids = Dictionary(uniqueKeysWithValues: mappings.map { ($0.name, $0.id) })
        let first = try #require(ids["A"])
        let middle = try #require(ids["B"])
        let hidden = try #require(ids["g1"])
        #expect(try moving("A", .up, in: mappings) == nil)
        #expect(try moving("A", .toTop, in: mappings) == nil)
        #expect(try moving("C", .down, in: mappings) == nil)
        #expect(try moving("C", .toBottom, in: mappings) == nil)
        #expect(try moving("A", .before(middle), in: mappings) == nil)
        #expect(try moving("B", .after(first), in: mappings) == nil)
        #expect(try moving("B", .before(middle), in: mappings) == nil)
        #expect(try moving("B", .after(middle), in: mappings) == nil)
        #expect(try moving("C", .before(hidden), in: mappings) == nil)
        #expect(try moving("g1", .toBottom, in: mappings) == nil)
        #expect(
            ShortcutListOrder.moving(UUID(), .up, in: mappings, listedIDs: ShortcutListFixture.listedIDs(mappings))
                == nil)
    }

    @Test("Only the commands that would move a shortcut are available")
    func availableCommands() {
        let ids = [UUID(), UUID(), UUID()]
        #expect(ShortcutListOrder.availableCommands(for: ids[0], listedIDs: ids) == [.down, .toBottom])
        #expect(ShortcutListOrder.availableCommands(for: ids[1], listedIDs: ids) == [.up, .down, .toTop, .toBottom])
        #expect(ShortcutListOrder.availableCommands(for: ids[2], listedIDs: ids) == [.up, .toTop])
        #expect(ShortcutListOrder.availableCommands(for: ids[0], listedIDs: [ids[0]]).isEmpty)
        #expect(ShortcutListOrder.availableCommands(for: UUID(), listedIDs: ids).isEmpty)
        #expect(ShortcutListMove.commands.map(\.title) == ["Move Up", "Move Down", "Move to Top", "Move to Bottom"])
    }
}

@Suite("Shortcut drag")
struct ShortcutDragTests {
    @Test("The half of the row under the pointer decides which side a shortcut lands on")
    func dropSides() throws {
        let row = UUID()
        let dragged = UUID()
        var drag = ShortcutDragState()
        _ = drag.begin(dragged)
        drag.hover(over: row, pointerY: 10, rowHeight: 56)
        #expect(drag.target == ShortcutDragState.Target(rowID: row, isBelow: false))
        drag.hover(over: row, pointerY: 40, rowHeight: 56)
        #expect(drag.target == ShortcutDragState.Target(rowID: row, isBelow: true))
        let result = drag.drop()
        let drop = try #require(result)
        #expect(drop.id == dragged)
        #expect(drop.move == .after(row))
        #expect(drag == ShortcutDragState())
    }

    @Test("A row isn't a target for itself, and leaving a row keeps the next row's indicator")
    func targets() {
        let rows = [UUID(), UUID(), UUID()]
        var drag = ShortcutDragState()
        _ = drag.begin(rows[0])
        drag.hover(over: rows[0], pointerY: 1, rowHeight: 56)
        #expect(drag.target == nil)
        drag.hover(over: rows[1], pointerY: 1, rowHeight: 56)
        drag.hover(over: rows[2], pointerY: 1, rowHeight: 56)
        drag.leave(rows[1])
        #expect(drag.target?.rowID == rows[2])
        drag.leave(rows[2])
        #expect(drag.target == nil)
        let drop = drag.drop()
        #expect(drop == nil)
    }

    @Test("A drop without a drag from this list moves nothing")
    func foreignDrop() {
        var drag = ShortcutDragState()
        drag.hover(over: UUID(), pointerY: 1, rowHeight: 56)
        let drop = drag.drop()
        #expect(drop == nil)
    }

    @Test("The payload is the identifier in KeyFlow's own type and nothing else")
    func payload() async throws {
        let id = UUID()
        var drag = ShortcutDragState()
        let provider = drag.begin(id)
        #expect(provider.registeredTypeIdentifiers == [UTType.keyFlowShortcutRow.identifier])
        let data: Data? = await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: .keyFlowShortcutRow) { data, _ in
                continuation.resume(returning: data)
            }
        }
        #expect(try #require(data) == Data(id.uuidString.utf8))
    }
}

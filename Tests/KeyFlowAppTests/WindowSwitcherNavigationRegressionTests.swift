import Foundation
import Testing

@testable import KeyFlowApp

@Suite("Window switcher navigation regressions")
struct WindowSwitcherNavigationRegressionTests {
    /// The furthest relative travel the drive procedure below ever uses on one axis.
    private static let maximumTravel = 0.3

    @Test("Every card of a 40-window grid is reachable at 0.25x within comfortable travel")
    func everyCardReachableAtLowestSpeedWithFortyWindows() {
        #expect(unreachableCards(itemCount: 40) == [])
    }

    @Test("Every card of an incomplete grid is reachable at 0.25x")
    func everyCardReachableAtLowestSpeedWithIncompleteGrid() {
        #expect(unreachableCards(itemCount: 23) == [])
    }

    @Test("Travel alone cannot reach the outer cards at 0.25x, so holding the edge is required")
    func travelAloneDoesNotReachOuterCardsAtLowestSpeed() {
        let grid = WindowSwitcherGridLayout(itemCount: 40)
        let initialIndex = grid.preferredInitialIndex
        var resolver = WindowSwitcherNavigationResolver()

        let index = resolver.index(
            translationX: Self.maximumTravel,
            translationY: 0,
            itemCount: 40,
            initialIndex: initialIndex,
            speed: 0.25
        )

        #expect(grid.position(for: index)?.column == 3)
        #expect(resolver.isHoldingEdge)
    }

    @Test("Edge repeat engages only past the edge distance and stops at the grid edge")
    func edgeRepeatEngagesOnlyAtEdgeAndNeverWraps() {
        let grid = WindowSwitcherGridLayout(itemCount: 40)
        let initialIndex = grid.preferredInitialIndex
        var resolver = WindowSwitcherNavigationResolver()

        let oneStep = resolver.index(
            translationX: 0.22,
            translationY: 0,
            itemCount: 40,
            initialIndex: initialIndex,
            speed: 0.25
        )
        #expect(!resolver.isHoldingEdge)
        #expect(resolver.repeatHeldEdge(itemCount: 40, initialIndex: initialIndex) == oneStep)

        _ = resolver.index(
            translationX: Self.maximumTravel,
            translationY: 0,
            itemCount: 40,
            initialIndex: initialIndex,
            speed: 0.25
        )
        var index = initialIndex
        for _ in 0..<10 {
            index = resolver.repeatHeldEdge(itemCount: 40, initialIndex: initialIndex)
        }
        #expect(grid.position(for: index) == WindowSwitcherGridPosition(row: 3, column: 4))

        // Easing back below the step boundary steps back from the repeated card.
        let easedBack = resolver.index(
            translationX: 0.1,
            translationY: 0,
            itemCount: 40,
            initialIndex: initialIndex,
            speed: 0.25
        )
        #expect(grid.position(for: easedBack) == WindowSwitcherGridPosition(row: 3, column: 3))
        #expect(!resolver.isHoldingEdge)
    }

    /// Drives the resolver the way a user would: push one axis to the trackpad edge, hold
    /// until the outline reaches the target row or column, ease back inside the edge zone
    /// (keeping the reached card), then do the same on the other axis. Returns every card
    /// that was not selected or needed more than the maximum travel.
    private func unreachableCards(itemCount: Int) -> [Int] {
        let grid = WindowSwitcherGridLayout(itemCount: itemCount)
        let initialIndex = grid.preferredInitialIndex
        guard let initial = grid.position(for: initialIndex) else { return Array(0..<itemCount) }
        var unreachable: [Int] = []
        for target in 0..<itemCount {
            guard let goal = grid.position(for: target) else { continue }
            var resolver = WindowSwitcherNavigationResolver()
            var x = 0.0
            var y = 0.0
            var index = initialIndex

            // Positive vertical travel moves toward row zero.
            let verticalDirection = (initial.row - goal.row).signum()
            if verticalDirection != 0 {
                y = Double(verticalDirection) * Self.maximumTravel
                index = resolver.index(
                    translationX: x,
                    translationY: y,
                    itemCount: itemCount,
                    initialIndex: initialIndex,
                    speed: 0.25
                )
                for _ in 0..<grid.rowCount where grid.position(for: index)?.row != goal.row {
                    index = resolver.repeatHeldEdge(itemCount: itemCount, initialIndex: initialIndex)
                }
                y = Double(verticalDirection) * 0.2
            }
            index = resolver.index(
                translationX: x,
                translationY: y,
                itemCount: itemCount,
                initialIndex: initialIndex,
                speed: 0.25
            )

            let column = grid.position(for: index)?.column ?? initial.column
            let horizontalDirection = (goal.column - column).signum()
            if horizontalDirection != 0 {
                x = Double(horizontalDirection) * Self.maximumTravel
                index = resolver.index(
                    translationX: x,
                    translationY: y,
                    itemCount: itemCount,
                    initialIndex: initialIndex,
                    speed: 0.25
                )
                for _ in 0..<grid.columnCount where grid.position(for: index)?.column != goal.column {
                    index = resolver.repeatHeldEdge(itemCount: itemCount, initialIndex: initialIndex)
                }
            }

            if index != target || abs(x) > Self.maximumTravel || abs(y) > Self.maximumTravel {
                unreachable.append(target)
            }
        }
        return unreachable
    }
}

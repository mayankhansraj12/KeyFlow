import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore

struct SwitchableWindow: Identifiable {
    let id: CGWindowID
    let windowID: CGWindowID
    let processID: pid_t
    let title: String
    let applicationName: String
    let bounds: CGRect
    let applicationIcon: NSImage
    let applicationElement: AXUIElement
    let windowElement: AXUIElement
    var thumbnail: NSImage?
    /// Minimized into the Dock when the catalog was read; activation unminimizes it.
    var isMinimized = false
    /// The window could not be identified unambiguously (no exact window id and a tied or
    /// loose geometry match). The card names the application, shows no thumbnail, and
    /// activation brings only the application forward.
    var activatesApplicationOnly = false
}

@MainActor
final class WindowSwitcherModel: ObservableObject {
    @Published private(set) var windows: [SwitchableWindow] = []
    @Published private(set) var selectedIndex = 0
    @Published private(set) var preferences: WindowSwitcherPreferences = .default
    @Published private(set) var appearance: OverlayAppearancePreferences = .default
    private var initialIndex = 0
    private var navigationSession = WindowSwitcherNavigationSession()

    var selectedWindow: SwitchableWindow? {
        windows.indices.contains(selectedIndex) ? windows[selectedIndex] : nil
    }

    /// True while the fingers are held at the far edge of an axis; the controller then
    /// repeats steps on a timer so every card stays reachable at the lowest speed.
    var isHoldingEdge: Bool { navigationSession.isHoldingEdge }

    func configure(
        windows: [SwitchableWindow],
        initialIndex: Int,
        translationX: Double,
        translationY: Double
    ) {
        self.windows = windows
        self.initialIndex = min(max(initialIndex, 0), max(windows.count - 1, 0))
        navigationSession.begin(translationX: translationX, translationY: translationY)
        selectedIndex = self.initialIndex
    }

    func updateSelection(translationX: Double, translationY: Double) {
        let updatedIndex = navigationSession.index(
            translationX: translationX,
            translationY: translationY,
            itemCount: windows.count,
            initialIndex: initialIndex,
            speed: preferences.navigationSpeed
        )
        guard updatedIndex != selectedIndex else { return }
        selectedIndex = updatedIndex
    }

    func repeatHeldEdge() {
        let updatedIndex = navigationSession.repeatHeldEdge(itemCount: windows.count, initialIndex: initialIndex)
        guard updatedIndex != selectedIndex else { return }
        selectedIndex = updatedIndex
    }

    func updateThumbnails(_ thumbnails: [CGWindowID: NSImage]) {
        guard !thumbnails.isEmpty else { return }
        var updatedWindows = windows
        var didUpdate = false
        for index in updatedWindows.indices {
            guard let thumbnail = thumbnails[updatedWindows[index].windowID] else { continue }
            updatedWindows[index].thumbnail = thumbnail
            didUpdate = true
        }
        if didUpdate { windows = updatedWindows }
    }

    func updatePreferences(_ preferences: WindowSwitcherPreferences) {
        self.preferences = preferences
    }

    func updateAppearance(_ appearance: OverlayAppearancePreferences) {
        self.appearance = appearance
    }

    func clearContent() {
        windows = []
        selectedIndex = 0
        initialIndex = 0
        navigationSession = WindowSwitcherNavigationSession()
    }
}

struct WindowSwitcherNavigationSession {
    private var originX = 0.0
    private var originY = 0.0
    private var resolver = WindowSwitcherNavigationResolver()

    var isHoldingEdge: Bool { resolver.isHoldingEdge }

    mutating func begin(translationX: Double, translationY: Double) {
        originX = translationX.isFinite ? translationX : 0
        originY = translationY.isFinite ? translationY : 0
        resolver.reset()
    }

    mutating func index(
        translationX: Double,
        translationY: Double,
        itemCount: Int,
        initialIndex: Int,
        speed: Double
    ) -> Int {
        resolver.index(
            translationX: translationX - originX,
            translationY: translationY - originY,
            itemCount: itemCount,
            initialIndex: initialIndex,
            speed: speed
        )
    }

    mutating func repeatHeldEdge(itemCount: Int, initialIndex: Int) -> Int {
        resolver.repeatHeldEdge(itemCount: itemCount, initialIndex: initialIndex)
    }
}

struct WindowSwitcherNavigationResolver {
    /// Relative finger travel (trackpad widths and heights) beyond which a held gesture keeps
    /// stepping toward the grid edge. It lies past the first step even at 0.25× and near the
    /// end of comfortable four-finger travel, so it engages only where travel alone runs out.
    static let horizontalEdgeRepeatDistance = 0.25
    static let verticalEdgeRepeatDistance = 0.24

    private var horizontalQuantizer = HystereticAxisQuantizer()
    private var verticalQuantizer = HystereticAxisQuantizer()
    private var horizontalSteps = 0
    private var verticalSteps = 0
    private var horizontalRepeats = 0
    private var verticalRepeats = 0
    private var horizontalHeldDirection = 0
    private var verticalHeldDirection = 0

    var isHoldingEdge: Bool { horizontalHeldDirection != 0 || verticalHeldDirection != 0 }

    mutating func reset() {
        self = Self()
    }

    mutating func index(
        translationX: Double,
        translationY: Double,
        itemCount: Int,
        initialIndex: Int,
        speed: Double
    ) -> Int {
        guard itemCount > 0 else { return 0 }
        let safeInitialIndex = min(max(initialIndex, 0), itemCount - 1)
        guard translationX.isFinite, translationY.isFinite else {
            horizontalHeldDirection = 0
            verticalHeldDirection = 0
            return safeInitialIndex
        }

        let profile = WindowSwitcherNavigationProfile(speed: speed)
        horizontalSteps = horizontalQuantizer.steps(
            translation: translationX,
            profile: profile.horizontal
        )
        verticalSteps = verticalQuantizer.steps(
            translation: translationY,
            profile: profile.vertical
        )
        horizontalHeldDirection = Self.edgeDirection(translationX, distance: Self.horizontalEdgeRepeatDistance)
        verticalHeldDirection = Self.edgeDirection(translationY, distance: Self.verticalEdgeRepeatDistance)
        return resolvedIndex(itemCount: itemCount, initialIndex: safeInitialIndex)
    }

    /// Advances one card along every axis held at its edge. Repeats stop at the grid edge
    /// instead of wrapping, and moving the fingers back steps back from the repeated card.
    mutating func repeatHeldEdge(itemCount: Int, initialIndex: Int) -> Int {
        guard itemCount > 0 else { return 0 }
        let safeInitialIndex = min(max(initialIndex, 0), itemCount - 1)
        let grid = WindowSwitcherGridLayout(itemCount: itemCount)
        guard let initialPosition = grid.position(for: safeInitialIndex) else { return safeInitialIndex }

        if verticalHeldDirection != 0 {
            let row = initialPosition.row - (verticalSteps + verticalRepeats + verticalHeldDirection)
            if (0..<grid.rowCount).contains(row) { verticalRepeats += verticalHeldDirection }
        }
        if horizontalHeldDirection != 0 {
            let row = min(max(initialPosition.row - (verticalSteps + verticalRepeats), 0), grid.rowCount - 1)
            let column = initialPosition.column + horizontalSteps + horizontalRepeats + horizontalHeldDirection
            if (0..<grid.itemCount(inRow: row)).contains(column) { horizontalRepeats += horizontalHeldDirection }
        }
        return resolvedIndex(itemCount: itemCount, initialIndex: safeInitialIndex)
    }

    private func resolvedIndex(itemCount: Int, initialIndex: Int) -> Int {
        let grid = WindowSwitcherGridLayout(itemCount: itemCount)
        guard let initialPosition = grid.position(for: initialIndex) else { return initialIndex }
        let targetRow = min(
            max(initialPosition.row - (verticalSteps + verticalRepeats), 0),
            grid.rowCount - 1
        )
        let targetColumn = min(
            max(initialPosition.column + horizontalSteps + horizontalRepeats, 0),
            max(grid.itemCount(inRow: targetRow) - 1, 0)
        )
        return min(itemCount - 1, targetRow * grid.columnCount + targetColumn)
    }

    private static func edgeDirection(_ translation: Double, distance: Double) -> Int {
        guard abs(translation) >= distance else { return 0 }
        return translation < 0 ? -1 : 1
    }
}

private struct HystereticAxisQuantizer {
    private var currentSteps = 0

    mutating func reset() {
        currentSteps = 0
    }

    mutating func steps(translation: Double, profile: WindowSwitcherAxisProfile) -> Int {
        let proposedSteps = Self.proposedSteps(translation: translation, profile: profile)
        guard proposedSteps != currentSteps else { return currentSteps }

        let sameDirection = proposedSteps != 0 && proposedSteps.signum() == currentSteps.signum()
        let movingFarther = sameDirection && abs(proposedSteps) > abs(currentSteps)
        let changingDirection = proposedSteps != 0 && proposedSteps.signum() != currentSteps.signum()
        if currentSteps == 0 || movingFarther || changingDirection {
            currentSteps = proposedSteps
            return currentSteps
        }

        let currentBoundary =
            profile.activationDistance
            + Double(max(abs(currentSteps) - 1, 0)) * profile.stepDistance
        if abs(translation) <= max(0, currentBoundary - profile.hysteresisDistance) {
            currentSteps = proposedSteps
        }
        return currentSteps
    }

    private static func proposedSteps(translation: Double, profile: WindowSwitcherAxisProfile) -> Int {
        guard abs(translation) >= profile.activationDistance else { return 0 }
        let additionalDistance = max(0, abs(translation) - profile.activationDistance)
        let steps = 1 + Int(additionalDistance / profile.stepDistance)
        return translation < 0 ? -steps : steps
    }
}

struct WindowSwitcherAxisProfile {
    let activationDistance: Double
    let stepDistance: Double
    let hysteresisDistance: Double
}

struct WindowSwitcherNavigationProfile {
    let horizontal: WindowSwitcherAxisProfile
    let vertical: WindowSwitcherAxisProfile

    init(speed: Double) {
        let speed = min(max(speed, 0.25), 2.5)
        horizontal = .init(
            activationDistance: 0.052 / speed,
            stepDistance: 0.075 / speed,
            hysteresisDistance: 0.013 / speed
        )
        vertical = .init(
            activationDistance: 0.047 / speed,
            stepDistance: 0.085 / speed,
            hysteresisDistance: 0.014 / speed
        )
    }
}

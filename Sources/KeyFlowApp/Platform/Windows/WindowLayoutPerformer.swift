import AppKit
import Foundation
import KeyFlowCore

/// Applies window layouts to the focused window. Screen geometry is read on
/// the main actor; every Accessibility call runs on a private serial queue.
@MainActor
final class WindowLayoutPerformer {
    static let restoreCacheLimit = 64

    private let accessor: any WindowFrameAccessing
    private let screens: @MainActor () -> [ScreenGeometry]
    private let frontmostProcess: @MainActor () -> pid_t?
    private let clock: @MainActor () -> Double
    private let queue = DispatchQueue(label: "app.keyflow.window-layout", qos: .userInitiated)
    private var cycle = WindowLayoutCycle()
    /// Frames before KeyFlow moved each window, newest last, for Restore.
    private var previousFrames: [(identity: Int, frame: LayoutRect)] = []

    init(
        accessor: any WindowFrameAccessing = AccessibilityWindowFrameAccessor(),
        screens: @escaping @MainActor () -> [ScreenGeometry] = WindowLayoutPerformer.systemScreens,
        frontmostProcess: @escaping @MainActor () -> pid_t? = {
            NSWorkspace.shared.frontmostApplication?.processIdentifier
        },
        clock: @escaping @MainActor () -> Double = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.accessor = accessor
        self.screens = screens
        self.frontmostProcess = frontmostProcess
        self.clock = clock
    }

    var cachedFrameCount: Int { previousFrames.count }

    func perform(_ layout: WindowLayout, settings: WindowManagementSettings) async throws {
        guard let pid = frontmostProcess() else { throw WindowLayoutError.noFocusedWindow }
        let displays = screens()
        let accessor = accessor
        let window = try await onQueue { try accessor.focusedWindow(processIdentifier: pid) }
        guard !window.isFullScreen else { throw WindowLayoutError.fullScreen }
        let target = try targetFrame(for: layout, window: window, displays: displays, settings: settings)
        guard window.isResizable || target.width == window.frame.width && target.height == window.frame.height
        else { throw WindowLayoutError.notResizable }
        if layout != .restore { remember(window) }
        let applied = try await onQueue { try accessor.setFrame(target, of: window) }
        // An app with a minimum size may refuse to shrink; keep it on screen.
        if let visible = visibleFrame(containing: target, in: displays),
            let anchored = anchored(applied, within: visible), anchored != applied
        {
            _ = try await onQueue { try accessor.setFrame(anchored, of: window) }
        }
        if layout == .restore { forget(window.identity) }
    }

    private func targetFrame(
        for layout: WindowLayout,
        window: FocusedWindow,
        displays: [ScreenGeometry],
        settings: WindowManagementSettings
    ) throws -> LayoutRect {
        let visibles = displays.map(\.visibleFrame)
        guard let index = WindowLayoutCalculator.screenIndex(for: window.frame, in: visibles) else {
            throw WindowLayoutError.failed
        }
        let gap = Double(settings.gapPoints)
        switch layout {
        case .restore:
            guard let previous = previousFrames.last(where: { $0.identity == window.identity }) else {
                throw WindowLayoutError.nothingToRestore
            }
            return previous.frame
        case .nextDisplay, .previousDisplay:
            let target = try neighbour(of: index, in: visibles, forward: layout == .nextDisplay)
            return WindowLayoutCalculator.move(window.frame, from: visibles[index], to: visibles[target])
        default:
            var step = cycle.step(for: layout, windowID: window.identity, at: clock())
            var screen = visibles[index]
            switch settings.repeatBehavior {
            case .cycleSizes:
                break
            case .moveToNextDisplay:
                if step > 0, visibles.count > 1 {
                    screen = visibles[try neighbour(of: index, in: visibles, forward: true)]
                }
                step = 0
            case .none:
                step = 0
            }
            guard
                let frame = WindowLayoutCalculator.frame(
                    for: layout, visible: screen, gap: gap, step: step, current: window.frame)
            else { throw WindowLayoutError.failed }
            return frame
        }
    }

    private func neighbour(of index: Int, in visibles: [LayoutRect], forward: Bool) throws -> Int {
        let order = WindowLayoutCalculator.displayOrder(visibles)
        guard order.count > 1, let position = order.firstIndex(of: index) else {
            throw WindowLayoutError.noOtherDisplay
        }
        let next = (position + (forward ? 1 : order.count - 1)) % order.count
        return order[next]
    }

    private func visibleFrame(containing frame: LayoutRect, in displays: [ScreenGeometry]) -> LayoutRect? {
        let visibles = displays.map(\.visibleFrame)
        return WindowLayoutCalculator.screenIndex(for: frame, in: visibles).map { visibles[$0] }
    }

    private func anchored(_ frame: LayoutRect, within visible: LayoutRect) -> LayoutRect? {
        var result = frame
        if result.x + result.width > visible.x + visible.width {
            result.x = visible.x + visible.width - result.width
        }
        if result.y + result.height > visible.y + visible.height {
            result.y = visible.y + visible.height - result.height
        }
        result.x = max(result.x, visible.x)
        result.y = max(result.y, visible.y)
        return result
    }

    private func remember(_ window: FocusedWindow) {
        forget(window.identity)
        previousFrames.append((window.identity, window.frame))
        if previousFrames.count > Self.restoreCacheLimit {
            previousFrames.removeFirst(previousFrames.count - Self.restoreCacheLimit)
        }
    }

    private func forget(_ identity: Int) {
        previousFrames.removeAll { $0.identity == identity }
    }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try work() }) }
        }
    }

    /// Displays in top-left-origin global points, the coordinate space
    /// Accessibility uses for window frames.
    static func systemScreens() -> [ScreenGeometry] {
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.height else { return [] }
        func flip(_ rect: NSRect) -> LayoutRect {
            LayoutRect(
                x: rect.origin.x, y: primaryHeight - rect.origin.y - rect.height, width: rect.width,
                height: rect.height)
        }
        return screens.map { ScreenGeometry(frame: flip($0.frame), visibleFrame: flip($0.visibleFrame)) }
    }
}

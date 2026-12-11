import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

/// A scripted window that records every frame KeyFlow sets.
private final class FakeWindowAccessor: WindowFrameAccessing, @unchecked Sendable {
    private let lock = NSLock()
    private var current: FocusedWindow
    private var applied: [LayoutRect] = []
    var minimumWidth: Double = 0
    var focusFailure: WindowLayoutError?

    init(frame: LayoutRect, identity: Int = 1, fullScreen: Bool = false, resizable: Bool = true) {
        current = FocusedWindow(
            identity: identity, frame: frame, isFullScreen: fullScreen, isResizable: resizable, handle: nil)
    }

    var frames: [LayoutRect] { lock.withLock { applied } }
    var frame: LayoutRect { lock.withLock { current.frame } }

    func focus(identity: Int, frame: LayoutRect) {
        lock.withLock {
            current = FocusedWindow(
                identity: identity, frame: frame, isFullScreen: false, isResizable: true, handle: nil)
        }
    }

    func focusedWindow(processIdentifier _: pid_t) throws -> FocusedWindow {
        try lock.withLock {
            if let focusFailure { throw focusFailure }
            return current
        }
    }

    func setFrame(_ frame: LayoutRect, of _: FocusedWindow) throws -> LayoutRect {
        lock.withLock {
            var accepted = frame
            accepted.width = max(accepted.width, minimumWidth)
            applied.append(frame)
            current = FocusedWindow(
                identity: current.identity, frame: accepted, isFullScreen: false, isResizable: true, handle: nil)
            return accepted
        }
    }
}

@MainActor
@Suite("Window layout performer", .serialized)
struct WindowLayoutPerformerTests {
    private let main = ScreenGeometry(
        frame: LayoutRect(x: 0, y: 0, width: 1200, height: 900),
        visibleFrame: LayoutRect(x: 0, y: 25, width: 1200, height: 875))
    private let right = ScreenGeometry(
        frame: LayoutRect(x: 1200, y: 0, width: 1000, height: 800),
        visibleFrame: LayoutRect(x: 1200, y: 0, width: 1000, height: 800))

    private func performer(
        _ accessor: FakeWindowAccessor, screens: [ScreenGeometry]? = nil, time: @escaping () -> Double = { 0 }
    )
        -> WindowLayoutPerformer
    {
        let displays = screens ?? [main, right]
        return WindowLayoutPerformer(
            accessor: accessor, screens: { displays }, frontmostProcess: { 42 }, clock: { time() })
    }

    @Test("A layout moves the focused window, and Restore puts it back")
    func layoutAndRestore() async throws {
        let original = LayoutRect(x: 100, y: 100, width: 500, height: 400)
        let accessor = FakeWindowAccessor(frame: original)
        let layouts = performer(accessor)
        try await layouts.perform(.leftHalf, settings: .default)
        #expect(accessor.frame == LayoutRect(x: 0, y: 25, width: 600, height: 875))
        #expect(layouts.cachedFrameCount == 1)
        try await layouts.perform(.restore, settings: .default)
        #expect(accessor.frame == original)
        #expect(layouts.cachedFrameCount == 0)
        await #expect(throws: WindowLayoutError.nothingToRestore) {
            try await layouts.perform(.restore, settings: .default)
        }
    }

    @Test("Repeating a half cycles its size, or moves it to the next display when chosen")
    func repeats() async throws {
        let accessor = FakeWindowAccessor(frame: LayoutRect(x: 100, y: 100, width: 500, height: 400))
        var now = 0.0
        let layouts = performer(accessor, time: { now })
        try await layouts.perform(.leftHalf, settings: .default)
        now = 1
        try await layouts.perform(.leftHalf, settings: .default)
        #expect(accessor.frame.width == 800)
        now = 2
        try await layouts.perform(.leftHalf, settings: WindowManagementSettings(repeatBehavior: .moveToNextDisplay))
        #expect(accessor.frame.x == 1200 && accessor.frame.width == 500)
        now = 10
        try await layouts.perform(.rightHalf, settings: WindowManagementSettings(gapPoints: 10, repeatBehavior: .none))
        #expect(accessor.frame.x + accessor.frame.width == 2190)
    }

    @Test("Display moves follow left-to-right order and need a second display")
    func displayMoves() async throws {
        let accessor = FakeWindowAccessor(frame: LayoutRect(x: 100, y: 125, width: 600, height: 400))
        try await performer(accessor).perform(.nextDisplay, settings: .default)
        #expect(accessor.frame.x >= 1200)
        try await performer(accessor).perform(.previousDisplay, settings: .default)
        #expect(accessor.frame.x < 1200)
        await #expect(throws: WindowLayoutError.noOtherDisplay) {
            try await performer(accessor, screens: [main]).perform(.nextDisplay, settings: .default)
        }
    }

    @Test("Full-screen, fixed-size, and missing windows are refused without moving anything")
    func refusals() async {
        let fullScreen = FakeWindowAccessor(frame: LayoutRect(x: 0, y: 0, width: 100, height: 100), fullScreen: true)
        await #expect(throws: WindowLayoutError.fullScreen) {
            try await performer(fullScreen).perform(.maximize, settings: .default)
        }
        let fixed = FakeWindowAccessor(frame: LayoutRect(x: 0, y: 0, width: 100, height: 100), resizable: false)
        await #expect(throws: WindowLayoutError.notResizable) {
            try await performer(fixed).perform(.maximize, settings: .default)
        }
        try? await performer(fixed).perform(.center, settings: .default)
        #expect(fixed.frames.count == 1)
        let missing = FakeWindowAccessor(frame: LayoutRect(x: 0, y: 0, width: 1, height: 1))
        missing.focusFailure = .noFocusedWindow
        await #expect(throws: WindowLayoutError.noFocusedWindow) {
            try await performer(missing).perform(.maximize, settings: .default)
        }
        let none = WindowLayoutPerformer(accessor: missing, screens: { [] }, frontmostProcess: { nil }, clock: { 0 })
        await #expect(throws: WindowLayoutError.noFocusedWindow) {
            try await none.perform(.maximize, settings: .default)
        }
        #expect(WindowLayoutError.fullScreen.errorDescription?.isEmpty == false)
    }

    @Test("A window that refuses to shrink is moved back inside the screen")
    func reanchoring() async throws {
        let accessor = FakeWindowAccessor(frame: LayoutRect(x: 100, y: 100, width: 500, height: 400))
        accessor.minimumWidth = 900
        try await performer(accessor).perform(.rightHalf, settings: .default)
        #expect(accessor.frames.count == 2)
        #expect(accessor.frame.x + accessor.frame.width <= 1200)
    }

    @Test("The restore cache keeps at most 64 windows")
    func cacheLimit() async throws {
        let accessor = FakeWindowAccessor(frame: LayoutRect(x: 100, y: 100, width: 500, height: 400))
        let layouts = performer(accessor)
        for identity in 0..<65 {
            accessor.focus(identity: identity, frame: LayoutRect(x: 100, y: 100, width: 500, height: 400))
            try await layouts.perform(.maximize, settings: .default)
        }
        #expect(layouts.cachedFrameCount == WindowLayoutPerformer.restoreCacheLimit)
        accessor.focus(identity: 0, frame: LayoutRect(x: 0, y: 25, width: 1200, height: 875))
        await #expect(throws: WindowLayoutError.nothingToRestore) {
            try await layouts.perform(.restore, settings: .default)
        }
    }
}

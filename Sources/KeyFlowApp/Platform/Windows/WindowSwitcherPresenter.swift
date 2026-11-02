import AppKit
import Foundation
import KeyFlowCore
import SwiftUI

@MainActor
final class SystemWindowSwitcherPresenter: WindowSwitcherPresenting {
    private let model: WindowSwitcherModel
    private lazy var panel: NSPanel = {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: WindowSwitcherView(model: model))
        return panel
    }()

    init(model: WindowSwitcherModel) {
        self.model = model
    }

    func show(windowCount: Int, cardSize: WindowSwitcherCardSize) {
        let screens = NSScreen.screens
        let screen =
            WindowSwitcherScreenSelector.screenIndex(
                containing: NSEvent.mouseLocation,
                in: screens.map(\.frame)
            ).map { screens[$0] } ?? NSScreen.main
        guard let screen else { return }
        let metrics = WindowSwitcherLayoutMetrics(cardSize)
        let grid = WindowSwitcherGridLayout(itemCount: windowCount)
        let horizontalMargin = min(72, max(32, screen.visibleFrame.width * 0.04))
        let maximumWidth = max(420, screen.visibleFrame.width - horizontalMargin)
        let preferredSize = metrics.preferredPanelSize(for: grid)
        let width = min(preferredSize.width, maximumWidth)
        let height = min(preferredSize.height, screen.visibleFrame.height - 56)
        let frame = CGRect(
            x: screen.visibleFrame.midX - width / 2,
            y: screen.visibleFrame.midY - height / 2,
            width: width,
            height: height
        )
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}

enum WindowSwitcherScreenSelector {
    /// Returns the screen under the pointer. AppKit frames are half-open, and the pointer
    /// resting on a screen's top or right edge lies exactly on its maximum edge, so an
    /// inclusive match is the fallback before giving up. Half-open matching runs first so
    /// a point on an edge shared by two displays keeps resolving to the same display.
    static func screenIndex(containing point: CGPoint, in frames: [CGRect]) -> Int? {
        if let index = frames.firstIndex(where: { $0.contains(point) }) { return index }
        return frames.firstIndex { frame in
            point.x >= frame.minX && point.x <= frame.maxX
                && point.y >= frame.minY && point.y <= frame.maxY
        }
    }
}

/// Closes the switcher when the system sleeps, the displays sleep, or the user session
/// resigns (fast user switching). Otherwise the panel could stay up across sleep and a later
/// small touch could finish the stale session and activate its selection.
final class WindowSwitcherInterruptionMonitor: @unchecked Sendable {
    static let notificationNames: [Notification.Name] = [
        NSWorkspace.willSleepNotification,
        NSWorkspace.screensDidSleepNotification,
        NSWorkspace.sessionDidResignActiveNotification,
    ]

    private let center: NotificationCenter
    private let observers: [any NSObjectProtocol]

    init(
        center: NotificationCenter,
        onInterruption: @escaping @MainActor @Sendable (Notification.Name) -> Void
    ) {
        self.center = center
        observers = Self.notificationNames.map { name in
            center.addObserver(forName: name, object: nil, queue: nil) { _ in
                // NSWorkspace posts these on the main thread; hop there if one ever is not.
                if Thread.isMainThread {
                    MainActor.assumeIsolated { onInterruption(name) }
                } else {
                    Task { @MainActor in onInterruption(name) }
                }
            }
        }
    }

    deinit {
        for observer in observers {
            center.removeObserver(observer)
        }
    }
}

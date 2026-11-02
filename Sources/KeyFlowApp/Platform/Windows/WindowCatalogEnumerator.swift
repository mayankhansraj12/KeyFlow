import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore

/// Reads WindowServer and Accessibility for one switcher session on a background queue. Every
/// Accessibility message can wait for the messaging timeout, and KeyFlow's own windows are read
/// like any other application's, which needs KeyFlow's main thread free to answer them.
enum SystemWindowEnumerator {
    /// Returns nil when the enumeration was cancelled before it finished.
    static func entries(
        scope: WindowSwitcherWindowScope,
        cancellation: WindowEnumerationCancellation,
        resolveWindowID: @escaping @Sendable (AXUIElement) -> CGWindowID?
    ) -> [WindowCatalogEntry]? {
        assert(!Thread.isMainThread, "Window enumeration must not block the main thread")
        let performance = KeyFlowPerformance.begin("EnumerateWindows", using: KeyFlowPerformance.windows)
        defer { performance.end() }
        guard
            let rawWindows = CGWindowListCopyWindowInfo(
                [.optionAll, .excludeDesktopElements],
                kCGNullWindowID
            ) as? [[CFString: Any]]
        else { return [] }

        let surfaces = windowServerSurfaces(rawWindows, scope: scope)
        var processIDs: [pid_t] = []
        var seenProcessIDs = Set<pid_t>()
        for surface in surfaces where seenProcessIDs.insert(surface.processID).inserted {
            processIDs.append(surface.processID)
        }
        guard !cancellation.isCancelled else { return nil }
        // One bounded Accessibility read per application instead of repeated attribute reads
        // per WindowServer surface.
        let snapshots = AccessibilitySnapshotReader.capture(
            processIDs: processIDs,
            cancellation: cancellation,
            resolveWindowID: resolveWindowID
        )
        guard !cancellation.isCancelled else { return nil }
        return WindowCatalogAssembler.entries(surfaces: surfaces, snapshots: snapshots)
    }

    private static func windowServerSurfaces(
        _ rawWindows: [[CFString: Any]],
        scope: WindowSwitcherWindowScope
    ) -> [WindowServerSurface] {
        var seen = Set<CGWindowID>()
        var applications: [pid_t: NSRunningApplication?] = [:]
        let surfaces: [WindowServerSurface] = rawWindows.compactMap { info in
            guard
                let windowID = number(info[kCGWindowNumber]).map(CGWindowID.init),
                seen.insert(windowID).inserted,
                let processID = number(info[kCGWindowOwnerPID]).map(pid_t.init),
                let layer = number(info[kCGWindowLayer]),
                (info[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1 > 0.05,
                let boundsDictionary = info[kCGWindowBounds] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary),
                bounds.width >= 160,
                bounds.height >= 100
            else { return nil }
            // WindowServer omits the key entirely for off-screen windows.
            let isOnscreen = (info[kCGWindowIsOnscreen] as? NSNumber)?.boolValue ?? false

            let cachedApplication = applications[processID] ?? NSRunningApplication(processIdentifier: processID)
            applications[processID] = cachedApplication
            guard
                let application = cachedApplication,
                !application.isTerminated,
                application.isFinishedLaunching,
                WindowCatalogFilter.includesWindow(
                    layer: layer,
                    isOnscreen: isOnscreen,
                    activationPolicy: application.activationPolicy,
                    bundleIdentifier: application.bundleIdentifier,
                    scope: scope
                )
            else { return nil }
            return WindowServerSurface(
                windowID: windowID,
                processID: processID,
                isOnscreen: isOnscreen,
                bounds: bounds,
                title: nonEmpty(info[kCGWindowName] as? String),
                applicationName: (info[kCGWindowOwnerName] as? String)
                    ?? application.localizedName
                    ?? "Application",
                applicationIsHidden: application.isHidden
            )
        }
        // Match on-screen surfaces first so a heuristic match never hands their
        // Accessibility window to an off-screen surface with the same frame.
        return surfaces.filter(\.isOnscreen) + surfaces.filter { !$0.isOnscreen }
    }

    private static func number(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }
}

/// Turns surfaces and Accessibility snapshots into cards. Pure, so it is testable without
/// WindowServer or Accessibility access.
enum WindowCatalogAssembler {
    /// `surfaces` are front to back with on-screen surfaces first. Each listed surface needs a
    /// live, user-selectable Accessibility window: apps also publish tabs, popovers, status
    /// items, toolbars, and short-lived render surfaces. Surfaces whose window cannot be
    /// identified unambiguously collapse into one card per application that activates only the
    /// application.
    static func entries(
        surfaces: [WindowServerSurface],
        snapshots: [pid_t: AccessibilityApplicationSnapshot]
    ) -> [WindowCatalogEntry] {
        var pairings = [AccessibilityWindowPairing?](repeating: nil, count: surfaces.count)
        for (processID, indices) in Dictionary(grouping: surfaces.indices, by: { surfaces[$0].processID }) {
            guard let snapshot = snapshots[processID] else { continue }
            let processPairings = AccessibilityWindowMatcher.pair(indices.map { surfaces[$0] }, with: snapshot.windows)
            for (offset, index) in indices.enumerated() {
                pairings[index] = processPairings[offset]
            }
        }

        var listed: [(entry: WindowCatalogEntry, visibility: SwitchableWindowVisibility)] = []
        var applicationCards: [pid_t: Int] = [:]
        for (index, surface) in surfaces.enumerated() {
            guard let pairing = pairings[index], let snapshot = snapshots[surface.processID] else { continue }
            switch pairing {
            case let .window(windowIndex):
                let window = snapshot.windows[windowIndex]
                guard
                    let visibility = WindowVisibilityRule.visibility(
                        isOnscreen: surface.isOnscreen,
                        isMinimized: window.isMinimized,
                        applicationIsHidden: surface.applicationIsHidden
                    )
                else { continue }
                listed.append((windowEntry(surface, window, snapshot), visibility))
            case let .ambiguous(windowIndex):
                guard
                    let visibility = WindowVisibilityRule.visibility(
                        isOnscreen: surface.isOnscreen,
                        isMinimized: snapshot.windows[windowIndex].isMinimized,
                        applicationIsHidden: surface.applicationIsHidden
                    )
                else { continue }
                if let card = applicationCards[surface.processID] {
                    listed[card].visibility = min(listed[card].visibility, visibility)
                } else {
                    applicationCards[surface.processID] = listed.count
                    listed.append((applicationEntry(surface, snapshot), visibility))
                }
            }
        }

        // Keep the WindowServer's front-to-back order within each visibility group so the
        // frontmost on-screen window still arrives first.
        return listed.enumerated()
            .sorted { ($0.element.visibility, $0.offset) < ($1.element.visibility, $1.offset) }
            .map(\.element.entry)
    }

    private static func windowEntry(
        _ surface: WindowServerSurface,
        _ window: AccessibilityWindowSnapshot,
        _ snapshot: AccessibilityApplicationSnapshot
    ) -> WindowCatalogEntry {
        WindowCatalogEntry(
            windowID: surface.windowID,
            processID: surface.processID,
            title: nonEmpty(window.title) ?? surface.title ?? surface.applicationName,
            applicationName: surface.applicationName,
            bounds: window.frame ?? surface.bounds,
            applicationElement: snapshot.element,
            windowElement: window.element,
            isMinimized: window.isMinimized,
            activatesApplicationOnly: false
        )
    }

    /// The card stands for the application: its title, element, and activation name no window.
    private static func applicationEntry(
        _ surface: WindowServerSurface,
        _ snapshot: AccessibilityApplicationSnapshot
    ) -> WindowCatalogEntry {
        WindowCatalogEntry(
            windowID: surface.windowID,
            processID: surface.processID,
            title: surface.applicationName,
            applicationName: surface.applicationName,
            bounds: surface.bounds,
            applicationElement: snapshot.element,
            windowElement: snapshot.element,
            isMinimized: false,
            activatesApplicationOnly: true
        )
    }
}

private func nonEmpty(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return value
}

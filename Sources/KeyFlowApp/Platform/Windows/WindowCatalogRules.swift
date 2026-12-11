import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore

enum WindowCatalogFilter {
    static func includesApplication(
        activationPolicy: NSApplication.ActivationPolicy,
        scope: WindowSwitcherWindowScope
    ) -> Bool {
        switch scope {
        case .standardApplications:
            activationPolicy == .regular
        case .allActiveWindows:
            true
        }
    }

    static func includesWindow(
        layer: Int,
        isOnscreen: Bool,
        activationPolicy: NSApplication.ActivationPolicy,
        bundleIdentifier: String?,
        scope: WindowSwitcherWindowScope
    ) -> Bool {
        guard includesApplication(activationPolicy: activationPolicy, scope: scope) else { return false }
        guard layer == 0 else { return false }

        // These processes expose WindowServer surfaces but never represent a
        // user-selectable application window. Keep the deny-list exact so
        // normal Apple apps such as Finder and Safari remain eligible.
        let shellBundleIdentifiers: Set<String> = [
            "com.apple.controlcenter",
            "com.apple.dock",
            "com.apple.notificationcenterui",
            "com.apple.systemuiserver",
            "com.apple.WindowManager",
        ]
        guard let bundleIdentifier else { return true }
        return !shellBundleIdentifiers.contains(bundleIdentifier)
    }

    static func includesAccessibilityWindow(role: String?, subrole: String?) -> Bool {
        guard role == kAXWindowRole as String else { return false }
        guard let subrole else { return true }
        return subrole == kAXStandardWindowSubrole as String
            || subrole == kAXDialogSubrole as String
    }
}

enum WindowGeometryMatcher {
    static func matches(accessibility: CGRect, windowServer: CGRect) -> Bool {
        let originTolerance: CGFloat = 24
        let widthTolerance = max(24, accessibility.width * 0.04)
        let heightTolerance = max(24, accessibility.height * 0.04)
        return abs(accessibility.origin.x - windowServer.origin.x) <= originTolerance
            && abs(accessibility.origin.y - windowServer.origin.y) <= originTolerance
            && abs(accessibility.width - windowServer.width) <= widthTolerance
            && abs(accessibility.height - windowServer.height) <= heightTolerance
    }

    static func score(accessibility: CGRect, accessibilityTitle: String?, windowServer: CGRect, title: String?)
        -> Double
    {
        var score = title != nil && accessibilityTitle == title ? 25.0 : 0
        score -= abs(accessibility.origin.x - windowServer.origin.x)
        score -= abs(accessibility.origin.y - windowServer.origin.y)
        score -= abs(accessibility.width - windowServer.width)
        score -= abs(accessibility.height - windowServer.height)
        return score
    }
}

/// Why a window is switchable. The order is the presentation order after the
/// WindowServer's own front-to-back order.
enum SwitchableWindowVisibility: Int, Comparable {
    case onscreen
    case minimized
    case applicationHidden

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum WindowVisibilityRule {
    /// WindowServer omits `kCGWindowIsOnscreen` for windows that are not on screen, so a
    /// missing key means "off screen". Off-screen windows are switchable only when they are
    /// minimized or belong to a hidden application; activation unminimizes or unhides them.
    /// Windows on other Spaces and ordered-out windows are not listed.
    static func visibility(
        isOnscreen: Bool,
        isMinimized: Bool,
        applicationIsHidden: Bool
    ) -> SwitchableWindowVisibility? {
        if isMinimized { return .minimized }
        if applicationIsHidden { return .applicationHidden }
        return isOnscreen ? .onscreen : nil
    }
}

/// How one WindowServer surface was paired with an Accessibility window.
enum AccessibilityWindowPairing: Equatable {
    /// The exact window id, or a unique geometry match close enough to trust.
    case window(Int)
    /// Geometry fits this window, but another window or surface fits as well, or the fit is
    /// loose. Background tabs of a hidden application share one frame, for example. Such a
    /// surface can only activate its application, never a specific window.
    case ambiguous(Int)
}

enum AccessibilityWindowMatcher {
    /// Geometry scores this close to each other count as a tie.
    static let tieMargin = 2.0
    /// A geometry pairing below this score is too loose to name a specific window: without
    /// a title match it allows at most 8 pt of combined origin and size difference.
    static let minimumConfidentScore = -8.0

    /// Pairs each WindowServer surface of one application (front to back, on-screen first)
    /// with at most one of its Accessibility windows. An exact id from the private mapping
    /// always wins. Geometry and title scoring is only a fallback for elements whose id could
    /// not be resolved: two maximized windows tie on geometry, background tabs share their
    /// window's frame, and titles are redacted without Screen Recording, so a fallback pairing
    /// names a specific window only when it is unique in both directions.
    static func pair(
        _ surfaces: [WindowServerSurface],
        with windows: [AccessibilityWindowSnapshot]
    ) -> [AccessibilityWindowPairing?] {
        var pairings = [AccessibilityWindowPairing?](repeating: nil, count: surfaces.count)
        var claimed = Set<Int>()
        var resolved = Set<Int>()
        for (surfaceIndex, surface) in surfaces.enumerated() {
            guard let exact = windows.firstIndex(where: { $0.windowID == surface.windowID }) else { continue }
            // An exact id is never re-paired by geometry, even when it is claimed or unsupported.
            resolved.insert(surfaceIndex)
            let window = windows[exact]
            guard
                !claimed.contains(exact),
                WindowCatalogFilter.includesAccessibilityWindow(role: window.role, subrole: window.subrole)
            else { continue }
            claimed.insert(exact)
            pairings[surfaceIndex] = .window(exact)
        }

        for (surfaceIndex, surface) in surfaces.enumerated() where !resolved.contains(surfaceIndex) {
            let scored = windows.indices.compactMap { windowIndex -> (index: Int, score: Double)? in
                guard windows[windowIndex].windowID == nil, !claimed.contains(windowIndex) else { return nil }
                return score(surface, windows[windowIndex]).map { (windowIndex, $0) }
            }
            guard let best = scored.max(by: { $0.score < $1.score }) else { continue }
            // Only one surface of a tab group is on screen, so surfaces compete for a window
            // only with surfaces of the same on-screen state.
            let rivalScores = surfaces.indices.compactMap { otherIndex -> Double? in
                guard
                    otherIndex != surfaceIndex,
                    !resolved.contains(otherIndex),
                    surfaces[otherIndex].isOnscreen == surface.isOnscreen
                else { return nil }
                return score(surfaces[otherIndex], windows[best.index])
            }
            // Another surface fits this window clearly better, so it is not this surface's window.
            if rivalScores.contains(where: { $0 > best.score + tieMargin }) { continue }
            let tiesAnotherWindow = scored.contains { $0.index != best.index && $0.score >= best.score - tieMargin }
            let tiesAnotherSurface = rivalScores.contains { $0 >= best.score - tieMargin }
            if tiesAnotherWindow || tiesAnotherSurface || best.score < minimumConfidentScore {
                pairings[surfaceIndex] = .ambiguous(best.index)
            } else {
                claimed.insert(best.index)
                resolved.insert(surfaceIndex)
                pairings[surfaceIndex] = .window(best.index)
            }
        }
        return pairings
    }

    private static func score(_ surface: WindowServerSurface, _ window: AccessibilityWindowSnapshot) -> Double? {
        guard
            WindowCatalogFilter.includesAccessibilityWindow(role: window.role, subrole: window.subrole),
            let frame = window.frame,
            // A minimized window is never on screen.
            !(surface.isOnscreen && window.isMinimized),
            WindowGeometryMatcher.matches(accessibility: frame, windowServer: surface.bounds)
        else { return nil }
        return WindowGeometryMatcher.score(
            accessibility: frame,
            accessibilityTitle: window.title,
            windowServer: surface.bounds,
            title: surface.title
        )
    }
}

/// Which focus requests one activation sends.
struct WindowActivationPlan: Equatable {
    let unhidesApplication: Bool
    let unminimizesWindow: Bool
    /// Accessibility focus and raise of the window plus WindowServer focus of its exact id.
    /// Without it, activation only brings the application forward.
    let focusesWindow: Bool

    init(activatesApplicationOnly: Bool, isMinimized: Bool, applicationIsHidden: Bool) {
        unhidesApplication = applicationIsHidden
        focusesWindow = !activatesApplicationOnly
        unminimizesWindow = focusesWindow && isMinimized
    }
}

/// What one activation request achieved. Any focus path counts as success: private
/// WindowServer focus, the public application-activation fallback, or Accessibility
/// raise/focus. Activation fails only when none of them worked.
struct WindowActivationOutcome: Equatable {
    var windowServerFocused: Bool
    var applicationActivated: Bool
    var accessibilityRaised: Bool
    var accessibilityFocused: Bool

    var succeeded: Bool {
        windowServerFocused || applicationActivated || accessibilityRaised || accessibilityFocused
    }
}

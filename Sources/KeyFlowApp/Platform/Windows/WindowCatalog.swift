import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore
import KeyFlowWindowServerBridge

@MainActor
protocol WindowCataloging: AnyObject {
    /// Starts listing switchable windows without blocking the main actor.
    func enumerateWindows(scope: WindowSwitcherWindowScope) -> WindowEnumeration
    /// Runs on the main actor. Every Accessibility message it sends is bounded by the messaging
    /// timeout set when the window was listed. The private SkyLight focus calls are not
    /// documented as thread-safe, so activation is not moved off the main actor.
    func activate(_ window: SwitchableWindow) throws
}

/// A catalog that already holds its windows, such as an in-memory catalog, answers at once.
@MainActor
protocol ImmediateWindowCataloging: WindowCataloging {
    func availableWindows(scope: WindowSwitcherWindowScope) -> [SwitchableWindow]
}

extension ImmediateWindowCataloging {
    func enumerateWindows(scope: WindowSwitcherWindowScope) -> WindowEnumeration {
        .ready(availableWindows(scope: scope))
    }
}

enum WindowCatalogError: LocalizedError {
    case noWindows
    case applicationUnavailable
    case applicationNotActivated
    case windowUnavailable

    var errorDescription: String? {
        switch self {
        case .noWindows: "No switchable windows are currently visible."
        case .applicationUnavailable: "The selected application's process is no longer available."
        case .applicationNotActivated: "The selected application could not be brought forward."
        case .windowUnavailable: "The selected window could not be raised."
        }
    }
}

@MainActor
final class SystemWindowCatalog: WindowCataloging {
    /// Reads the cards for one scope on the enumeration queue; nil once cancelled.
    typealias EntryReader =
        @Sendable (WindowSwitcherWindowScope, WindowEnumerationCancellation) -> [WindowCatalogEntry]?

    /// Evaluated once per launch; a fallback decision is logged once.
    private static let focusDecision: WindowServerFocusDecision = {
        let available = KFWGetFocusAvailability() == KFWStatus(KFWStatusAvailable)
        let decision = WindowServerCompatibilityPolicy.evaluate(.current(focusSymbolsAvailable: available))
        if case let .fallback(reason) = decision {
            KeyFlowLog.actions.notice("Window focus uses the public fallback: \(reason, privacy: .public)")
        }
        return decision
    }()

    /// Resolves the exact WindowServer id behind an Accessibility window. When the private
    /// symbol is missing, matching falls back to geometry and title (logged once).
    private static let windowIDResolver: @Sendable (AXUIElement) -> CGWindowID? = {
        guard KFWAccessibilityWindowIDAvailable() else {
            KeyFlowLog.actions.notice("Exact window mapping is unavailable; matching windows by geometry")
            return { _ in nil }
        }
        return { element in
            var windowID: UInt32 = 0
            return KFWGetAccessibilityWindowID(element, &windowID) ? CGWindowID(windowID) : nil
        }
    }()

    private let readEntries: EntryReader?

    /// `readEntries` replaces the WindowServer and Accessibility reads in tests.
    init(readEntries: EntryReader? = nil) {
        self.readEntries = readEntries
    }

    func enumerateWindows(scope: WindowSwitcherWindowScope) -> WindowEnumeration {
        let request = WindowEnumerationRequest()
        let cancellation = request.cancellation
        let read =
            readEntries
            ?? { [resolveWindowID = Self.windowIDResolver] scope, cancellation in
                SystemWindowEnumerator.entries(
                    scope: scope,
                    cancellation: cancellation,
                    resolveWindowID: resolveWindowID
                )
            }
        // WindowServer and Accessibility reads can each wait for the messaging timeout, so they
        // never run on the main actor. Only the icon lookup happens there, once the list arrives.
        DispatchQueue.global(qos: .userInteractive).async {
            guard let entries = read(scope, cancellation) else { return }
            Task { @MainActor in
                guard !request.isCancelled else { return }
                request.complete(with: Self.windows(from: entries))
            }
        }
        return .pending(request)
    }

    func activate(_ window: SwitchableWindow) throws {
        let performance = KeyFlowPerformance.begin("ActivateWindow", using: KeyFlowPerformance.windows)
        defer { performance.end() }
        guard
            let application = NSRunningApplication(processIdentifier: window.processID),
            !application.isTerminated
        else {
            throw WindowCatalogError.applicationUnavailable
        }

        let plan = WindowActivationPlan(
            activatesApplicationOnly: window.activatesApplicationOnly,
            isMinimized: window.isMinimized,
            applicationIsHidden: application.isHidden
        )
        // Hidden applications and minimized windows are listed, so restore them first.
        let unhidden: Bool? = plan.unhidesApplication ? application.unhide() : nil
        guard plan.focusesWindow else {
            try activateApplicationOnly(window, application: application, unhidden: unhidden)
            return
        }
        // Use the exact AX window retained when the gesture began. Re-enumerating here and
        // matching by a mutable title or frame made release unreliable when a window moved,
        // changed title, or an application exposed several similar windows.
        let target = window.windowElement
        let unminimizeResult: AXError? =
            plan.unminimizesWindow
            ? AXUIElementSetAttributeValue(target, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            : nil
        let focusedWindowResult = AXUIElementSetAttributeValue(
            window.applicationElement,
            kAXFocusedWindowAttribute as CFString,
            target
        )
        let mainResult = AXUIElementSetAttributeValue(target, kAXMainAttribute as CFString, kCFBooleanTrue)
        let focusedResult = AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        let windowServerFocused = focusWithWindowServer(window)
        var applicationActivated: Bool?
        var frontmostResult: AXError?
        if !windowServerFocused {
            // Public fallback when SkyLight focus is unavailable, blocked, or rejected.
            applicationActivated = application.activate(options: [])
            frontmostResult = AXUIElementSetAttributeValue(
                window.applicationElement,
                kAXFrontmostAttribute as CFString,
                kCFBooleanTrue
            )
        }
        let finalRaiseResult = AXUIElementPerformAction(target, kAXRaiseAction as CFString)
        let outcome = WindowActivationOutcome(
            windowServerFocused: windowServerFocused,
            applicationActivated: applicationActivated == true || frontmostResult == .success,
            accessibilityRaised: finalRaiseResult == .success,
            accessibilityFocused: focusedWindowResult == .success
                && (mainResult == .success || focusedResult == .success)
        )
        KeyFlowLog.actions.info(
            "Window activation pid=\(window.processID, privacy: .public) unhide=\(Self.describe(unhidden), privacy: .public) unminimize=\(Self.describe(unminimizeResult), privacy: .public) focusWindow=\(focusedWindowResult.rawValue, privacy: .public) main=\(mainResult.rawValue, privacy: .public) focused=\(focusedResult.rawValue, privacy: .public) windowServer=\(windowServerFocused, privacy: .public) activate=\(Self.describe(applicationActivated), privacy: .public) frontmost=\(Self.describe(frontmostResult), privacy: .public) finalRaise=\(finalRaiseResult.rawValue, privacy: .public) succeeded=\(outcome.succeeded, privacy: .public)"
        )
        guard outcome.succeeded else { throw WindowCatalogError.windowUnavailable }
    }

    /// The listed window could not be identified unambiguously, so no specific window is
    /// focused or raised; success means only that the application came forward.
    private func activateApplicationOnly(
        _ window: SwitchableWindow,
        application: NSRunningApplication,
        unhidden: Bool?
    ) throws {
        let activated = application.activate(options: [])
        let frontmostResult = AXUIElementSetAttributeValue(
            window.applicationElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        )
        let outcome = WindowActivationOutcome(
            windowServerFocused: false,
            applicationActivated: activated || frontmostResult == .success,
            accessibilityRaised: false,
            accessibilityFocused: false
        )
        KeyFlowLog.actions.info(
            "Application-only activation (ambiguous window match) pid=\(window.processID, privacy: .public) unhide=\(Self.describe(unhidden), privacy: .public) activate=\(activated, privacy: .public) frontmost=\(frontmostResult.rawValue, privacy: .public) succeeded=\(outcome.succeeded, privacy: .public)"
        )
        guard outcome.succeeded else { throw WindowCatalogError.applicationNotActivated }
    }

    private func focusWithWindowServer(_ window: SwitchableWindow) -> Bool {
        guard Self.focusDecision == .allowed else { return false }
        var report = KFWFocusReport()
        let focused = KFWFocusWindow(window.processID, window.windowID, &report)
        KeyFlowLog.actions.info(
            "SkyLight focus pid=\(window.processID, privacy: .public) processLookup=\(Self.describe(report.process_lookup), privacy: .public) setFront=\(Self.describe(report.set_front_process), privacy: .public) keyDown=\(Self.describe(report.key_window_down), privacy: .public) keyUp=\(Self.describe(report.key_window_up), privacy: .public) focused=\(focused, privacy: .public)"
        )
        return focused
    }
}

extension SystemWindowCatalog {
    private static func describe(_ value: Bool?) -> String {
        value.map { $0 ? "true" : "false" } ?? "skipped"
    }

    private static func describe(_ value: AXError?) -> String {
        value.map { String($0.rawValue) } ?? "skipped"
    }

    private static func describe(_ step: Int32) -> String {
        step == Int32.min ? "skipped" : String(step)
    }

    /// Looks up each application's icon once, on the main actor.
    private static func windows(from entries: [WindowCatalogEntry]) -> [SwitchableWindow] {
        var icons: [pid_t: NSImage] = [:]
        return entries.map { entry in
            let icon =
                icons[entry.processID]
                ?? NSRunningApplication(processIdentifier: entry.processID).flatMap(applicationIcon)
                ?? NSWorkspace.shared.icon(for: .applicationBundle)
            icons[entry.processID] = icon
            return SwitchableWindow(
                id: entry.windowID,
                windowID: entry.windowID,
                processID: entry.processID,
                title: entry.title,
                applicationName: entry.applicationName,
                bounds: entry.bounds,
                applicationIcon: icon,
                applicationElement: entry.applicationElement,
                windowElement: entry.windowElement,
                thumbnail: nil,
                isMinimized: entry.isMinimized,
                activatesApplicationOnly: entry.activatesApplicationOnly
            )
        }
    }

    private static func applicationIcon(_ application: NSRunningApplication) -> NSImage? {
        if let icon = application.icon { return icon }
        guard let bundleURL = application.bundleURL else { return nil }
        return NSWorkspace.shared.icon(forFile: bundleURL.path)
    }
}

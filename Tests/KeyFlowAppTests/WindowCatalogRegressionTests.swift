import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Window catalog regressions")
struct WindowCatalogRegressionTests {
    @Test("Exact window ids pair tied maximized windows correctly regardless of Accessibility order")
    func exactWindowIDWinsOverGeometry() {
        let frame = CGRect(x: 0, y: 25, width: 1440, height: 875)
        // Accessibility lists window 202 first; both frames tie and titles are redacted.
        let windows = [
            accessibilityWindow(windowID: 202, frame: frame),
            accessibilityWindow(windowID: 201, frame: frame),
        ]

        let pairings = AccessibilityWindowMatcher.pair(
            [surface(windowID: 201, bounds: frame), surface(windowID: 202, bounds: frame)],
            with: windows
        )

        #expect(pairings == [.window(1), .window(0)])
    }

    @Test("An exact window id is never re-paired by geometry once claimed or unsupported")
    func exactWindowIDDoesNotFallBackToGeometry() {
        let frame = CGRect(x: 10, y: 40, width: 900, height: 600)
        let windows = [
            accessibilityWindow(windowID: 301, frame: frame),
            accessibilityWindow(windowID: 302, frame: frame, subrole: kAXFloatingWindowSubrole as String),
        ]

        let pairings = AccessibilityWindowMatcher.pair(
            [
                surface(windowID: 301, bounds: frame),
                surface(windowID: 301, bounds: frame),
                surface(windowID: 302, bounds: frame),
                surface(windowID: 999, bounds: frame),
            ],
            with: windows
        )

        #expect(pairings == [.window(0), nil, nil, nil])
    }

    @Test("Without exact ids the geometry and title heuristic still pairs windows")
    func geometryFallbackWithoutExactIDs() {
        let editor = CGRect(x: 0, y: 25, width: 1200, height: 800)
        let palette = CGRect(x: 1210, y: 25, width: 220, height: 400)
        let windows = [
            accessibilityWindow(windowID: nil, frame: palette, title: "Palette"),
            accessibilityWindow(windowID: nil, frame: editor, title: "Draft"),
            accessibilityWindow(windowID: nil, frame: editor, title: "Notes"),
        ]

        let pairings = AccessibilityWindowMatcher.pair(
            [surface(windowID: 5, bounds: editor, title: "Notes"), surface(windowID: 6, bounds: editor)],
            with: windows
        )

        #expect(pairings == [.window(2), .window(1)])
    }

    @Test("Minimized and hidden-application windows are switchable; other off-screen windows are not")
    func visibilityRuleIncludesMinimizedAndHidden() {
        #expect(
            WindowVisibilityRule.visibility(isOnscreen: true, isMinimized: false, applicationIsHidden: false)
                == .onscreen)
        #expect(
            WindowVisibilityRule.visibility(isOnscreen: false, isMinimized: true, applicationIsHidden: false)
                == .minimized
        )
        #expect(
            WindowVisibilityRule.visibility(isOnscreen: false, isMinimized: false, applicationIsHidden: true)
                == .applicationHidden
        )
        #expect(
            WindowVisibilityRule.visibility(isOnscreen: false, isMinimized: false, applicationIsHidden: false) == nil)
        #expect(SwitchableWindowVisibility.onscreen < .minimized)
        #expect(SwitchableWindowVisibility.minimized < .applicationHidden)
    }

    @Test("Activation succeeds through any focus path and fails only when nothing worked")
    func activationOutcomeCountsEveryFocusPath() {
        let nothing = WindowActivationOutcome(
            windowServerFocused: false,
            applicationActivated: false,
            accessibilityRaised: false,
            accessibilityFocused: false
        )
        var windowServerOnly = nothing
        windowServerOnly.windowServerFocused = true
        var fallbackOnly = nothing
        fallbackOnly.applicationActivated = true
        var raiseOnly = nothing
        raiseOnly.accessibilityRaised = true
        var focusOnly = nothing
        focusOnly.accessibilityFocused = true

        #expect(!nothing.succeeded)
        // An application without AXRaise or focus attributes still succeeds when focused.
        #expect(windowServerOnly.succeeded)
        #expect(fallbackOnly.succeeded)
        #expect(raiseOnly.succeeded)
        #expect(focusOnly.succeeded)
    }

    @Test("Window-server focus falls back when disabled, missing, or blocked")
    func windowServerCompatibilityGate() {
        func context(available: Bool = true, build: String = "25A100", disabled: Bool = false)
            -> WindowServerCompatibilityContext
        {
            WindowServerCompatibilityContext(
                focusSymbolsAvailable: available,
                operatingSystemBuild: build,
                forceDisabled: disabled
            )
        }

        #expect(WindowServerCompatibilityPolicy.evaluate(context(), blockedBuildPrefixes: []) == .allowed)
        #expect(
            WindowServerCompatibilityPolicy.evaluate(context(disabled: true), blockedBuildPrefixes: [])
                == .fallback("disabled by KEYFLOW_DISABLE_WINDOW_SERVER_FOCUS")
        )
        #expect(
            WindowServerCompatibilityPolicy.evaluate(context(available: false), blockedBuildPrefixes: [])
                == .fallback("SkyLight focus symbols are unavailable")
        )
        #expect(
            WindowServerCompatibilityPolicy.evaluate(context(build: "25A100"), blockedBuildPrefixes: ["25A"])
                == .fallback("macOS build 25A100 is blocked")
        )
    }

    @Test("The screen under the pointer includes its maximum edges")
    func screenSelectionIncludesMaximumEdges() {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let secondary = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let frames = [primary, secondary]

        #expect(WindowSwitcherScreenSelector.screenIndex(containing: CGPoint(x: 700, y: 900), in: frames) == 0)
        #expect(WindowSwitcherScreenSelector.screenIndex(containing: CGPoint(x: 3360, y: 500), in: frames) == 1)
        #expect(WindowSwitcherScreenSelector.screenIndex(containing: CGPoint(x: 2000, y: 1080), in: frames) == 1)
        // A shared edge keeps resolving to the display that owns it under half-open rules.
        #expect(WindowSwitcherScreenSelector.screenIndex(containing: CGPoint(x: 1440, y: 300), in: frames) == 1)
        #expect(WindowSwitcherScreenSelector.screenIndex(containing: CGPoint(x: 5000, y: 300), in: frames) == nil)
    }

    @Test("Small cards move the selected window title into a caption instead of hiding it")
    func smallCardsKeepSelectedTitleVisible() {
        let metrics = WindowSwitcherLayoutMetrics(.balanced)
        let available = CGSize(width: 1400, height: 900)

        let roomy = WindowSwitcherResolvedLayout(
            itemCount: 40,
            metrics: metrics,
            availableSize: available,
            showsTitles: true
        )
        let crowded = WindowSwitcherResolvedLayout(
            itemCount: 60,
            metrics: metrics,
            availableSize: available,
            showsTitles: true
        )
        let untitled = WindowSwitcherResolvedLayout(
            itemCount: 60,
            metrics: metrics,
            availableSize: available,
            showsTitles: false
        )

        #expect(roomy.titlePlacement == .inCards)
        #expect(roomy.cardWidth >= WindowSwitcherResolvedLayout.minimumInlineTitleWidth)
        #expect(crowded.titlePlacement == .selectedCaption)
        #expect(crowded.cardWidth < WindowSwitcherResolvedLayout.minimumInlineTitleWidth)
        #expect(
            crowded.contentSize.height
                <= available.height - metrics.outerPadding * 2 - WindowSwitcherResolvedLayout.captionHeight + 0.5
        )
        #expect(untitled.titlePlacement == .hidden)
    }

    private func surface(windowID: CGWindowID, bounds: CGRect, title: String? = nil) -> WindowServerSurface {
        WindowServerSurface(
            windowID: windowID,
            processID: getpid(),
            isOnscreen: true,
            bounds: bounds,
            title: title,
            applicationName: "Tests",
            applicationIsHidden: false
        )
    }

    private func accessibilityWindow(
        windowID: CGWindowID?,
        frame: CGRect,
        title: String? = nil,
        subrole: String = kAXStandardWindowSubrole as String
    ) -> AccessibilityWindowSnapshot {
        AccessibilityWindowSnapshot(
            element: AXUIElementCreateApplication(getpid()),
            windowID: windowID,
            role: kAXWindowRole as String,
            subrole: subrole,
            title: title,
            frame: frame,
            isMinimized: false
        )
    }
}

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

/// NF-10: without `_AXUIElementGetWindow`, a geometry match that ties with another candidate
/// or fits only loosely never names a specific window; the card activates its application.
@Suite("Window catalog ambiguous geometry")
struct WindowCatalogAmbiguityTests {
    private let maximized = CGRect(x: 0, y: 25, width: 1440, height: 875)

    @Test("Two maximized windows without exact ids tie, so neither surface names a window")
    func tiedWindowsAreAmbiguous() {
        let windows = [
            accessibilityWindow(frame: maximized, title: "Draft"),
            accessibilityWindow(frame: maximized, title: "Notes"),
        ]

        let pairings = AccessibilityWindowMatcher.pair(
            [surface(1, bounds: maximized), surface(2, bounds: maximized)],
            with: windows
        )
        let entries = WindowCatalogAssembler.entries(
            surfaces: [surface(1, bounds: maximized), surface(2, bounds: maximized)],
            snapshots: [getpid(): application(windows)]
        )

        #expect(pairings == [.ambiguous(0), .ambiguous(0)])
        #expect(entries.count == 1)
        #expect(entries.first?.activatesApplicationOnly == true)
        #expect(entries.first?.title == "Tests")
    }

    @Test("Background tabs of a hidden application never win the geometry fallback")
    func hiddenApplicationTabsActivateTheApplication() {
        let tabs = (1...3).map { surface(CGWindowID(40 + $0), bounds: maximized, isOnscreen: false, hidden: true) }
        let windows = [accessibilityWindow(frame: maximized, title: "Selected tab")]

        let pairings = AccessibilityWindowMatcher.pair(tabs, with: windows)
        let entries = WindowCatalogAssembler.entries(surfaces: tabs, snapshots: [getpid(): application(windows)])

        #expect(pairings == [.ambiguous(0), .ambiguous(0), .ambiguous(0)])
        #expect(entries.count == 1)
        #expect(entries.first?.activatesApplicationOnly == true)
        #expect(entries.first?.title == "Tests")
        #expect(entries.first?.isMinimized == false)
    }

    @Test("A hidden application keeps exact activation for windows that are unique")
    func hiddenApplicationUniqueWindowsKeepWindowActivation() {
        let side = CGRect(x: 1460, y: 25, width: 600, height: 700)
        let surfaces = [
            surface(51, bounds: maximized, isOnscreen: false, hidden: true),
            surface(52, bounds: maximized, isOnscreen: false, hidden: true),
            surface(53, bounds: side, isOnscreen: false, hidden: true),
        ]
        let windows = [
            accessibilityWindow(frame: maximized, title: "Tabbed"),
            accessibilityWindow(frame: side, title: "Single"),
        ]

        let entries = WindowCatalogAssembler.entries(surfaces: surfaces, snapshots: [getpid(): application(windows)])

        #expect(entries.map(\.windowID) == [51, 53])
        #expect(entries.map(\.activatesApplicationOnly) == [true, false])
        #expect(entries.last?.title == "Single")
    }

    @Test("A visible tabbed window still pairs with its on-screen surface")
    func onscreenTabWinsOverBackgroundTabs() {
        let surfaces = [
            surface(61, bounds: maximized),
            surface(62, bounds: maximized, isOnscreen: false),
            surface(63, bounds: maximized, isOnscreen: false),
        ]
        let windows = [accessibilityWindow(frame: maximized, title: "Selected tab")]

        let pairings = AccessibilityWindowMatcher.pair(surfaces, with: windows)
        let entries = WindowCatalogAssembler.entries(surfaces: surfaces, snapshots: [getpid(): application(windows)])

        #expect(pairings == [.window(0), nil, nil])
        #expect(entries.map(\.windowID) == [61])
        #expect(entries.first?.activatesApplicationOnly == false)
        #expect(entries.first?.title == "Selected tab")
    }

    @Test("A minimized window never pairs with an on-screen surface of the same frame")
    func minimizedWindowDoesNotTieWithOnscreenWindow() {
        let windows = [
            accessibilityWindow(frame: maximized, title: "Minimized", isMinimized: true),
            accessibilityWindow(frame: maximized, title: "Visible"),
        ]

        let pairings = AccessibilityWindowMatcher.pair(
            [surface(71, bounds: maximized), surface(72, bounds: maximized, isOnscreen: false)],
            with: windows
        )

        #expect(pairings == [.window(1), .window(0)])
    }

    @Test("A loose geometry match is not trusted, but a close one is")
    func looseGeometryIsAmbiguous() {
        let windows = [accessibilityWindow(frame: maximized, title: "Only")]
        let loose = maximized.offsetBy(dx: 6, dy: 4)
        let close = maximized.offsetBy(dx: 3, dy: 2)

        let loosePairing = AccessibilityWindowMatcher.pair([surface(81, bounds: loose)], with: windows)
        let closePairing = AccessibilityWindowMatcher.pair([surface(82, bounds: close)], with: windows)

        #expect(loosePairing == [.ambiguous(0)])
        #expect(closePairing == [.window(0)])
    }

    @Test("A window-server title that matches one tied window resolves the tie")
    func titleResolvesGeometryTie() {
        let windows = [
            accessibilityWindow(frame: maximized, title: "Draft"),
            accessibilityWindow(frame: maximized, title: "Notes"),
        ]

        let pairings = AccessibilityWindowMatcher.pair(
            [surface(91, bounds: maximized, title: "Notes"), surface(92, bounds: maximized, title: "Draft")],
            with: windows
        )

        #expect(pairings == [.window(1), .window(0)])
    }

    @Test("Application-only activation never focuses, raises, or unminimizes a window")
    func applicationOnlyPlanSkipsWindowRequests() {
        let applicationOnly = WindowActivationPlan(
            activatesApplicationOnly: true,
            isMinimized: true,
            applicationIsHidden: true
        )
        let exact = WindowActivationPlan(activatesApplicationOnly: false, isMinimized: true, applicationIsHidden: true)

        #expect(applicationOnly.unhidesApplication)
        #expect(!applicationOnly.unminimizesWindow)
        #expect(!applicationOnly.focusesWindow)
        #expect(exact.unhidesApplication)
        #expect(exact.unminimizesWindow)
        #expect(exact.focusesWindow)
    }

    @Test("Application-only activation succeeds only when the application came forward")
    func applicationOnlyOutcomeIsHonest() {
        let activated = WindowActivationOutcome(
            windowServerFocused: false,
            applicationActivated: true,
            accessibilityRaised: false,
            accessibilityFocused: false
        )
        var refused = activated
        refused.applicationActivated = false

        #expect(activated.succeeded)
        #expect(!refused.succeeded)
        #expect(
            WindowCatalogError.applicationNotActivated.localizedDescription
                == "The selected application could not be brought forward."
        )
    }

    @MainActor
    @Test("Application-only cards are never sent for thumbnail capture")
    func applicationOnlyCardsHaveNoThumbnail() async throws {
        var applicationCard = makeSwitchableWindow(id: 2)
        applicationCard.activatesApplicationOnly = true
        let windows = [makeSwitchableWindow(id: 1), applicationCard, makeSwitchableWindow(id: 3)]
        let thumbnails = RecordingSwitcherThumbnails()
        let controller = WindowSwitcherController(
            catalog: SwitcherTestCatalog(windows: windows),
            thumbnails: thumbnails,
            presenter: SwitcherTestPresenter(),
            interruptionCenter: NotificationCenter(),
            edgeRepeatInterval: .seconds(60)
        )
        controller.setEnabled(true)

        let session = try controller.begin(translationX: 0, translationY: 0)
        let deadline = ContinuousClock.now + .seconds(2)
        while thumbnails.captureRequests.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(2))
        }
        controller.cancel(session)

        #expect(thumbnails.cacheRequests == [[3, 1]])
        #expect(thumbnails.captureRequests == [[1, 3]])
    }

    private func surface(
        _ windowID: CGWindowID,
        bounds: CGRect,
        title: String? = nil,
        isOnscreen: Bool = true,
        hidden: Bool = false
    ) -> WindowServerSurface {
        WindowServerSurface(
            windowID: windowID,
            processID: getpid(),
            isOnscreen: isOnscreen,
            bounds: bounds,
            title: title,
            applicationName: "Tests",
            applicationIsHidden: hidden
        )
    }

    private func accessibilityWindow(
        frame: CGRect,
        title: String?,
        isMinimized: Bool = false
    ) -> AccessibilityWindowSnapshot {
        AccessibilityWindowSnapshot(
            element: AXUIElementCreateApplication(getpid()),
            windowID: nil,
            role: kAXWindowRole as String,
            subrole: kAXStandardWindowSubrole as String,
            title: title,
            frame: frame,
            isMinimized: isMinimized
        )
    }

    private func application(_ windows: [AccessibilityWindowSnapshot]) -> AccessibilityApplicationSnapshot {
        AccessibilityApplicationSnapshot(element: AXUIElementCreateApplication(getpid()), windows: windows)
    }
}

@MainActor
private final class RecordingSwitcherThumbnails: WindowThumbnailProviding {
    private(set) var cacheRequests: [[CGWindowID]] = []
    private(set) var captureRequests: [[CGWindowID]] = []

    func cachedThumbnails(for windows: [SwitchableWindow]) -> [CGWindowID: NSImage] {
        cacheRequests.append(windows.map(\.windowID))
        return [:]
    }

    func thumbnails(
        for windows: [SwitchableWindow],
        onUpdate _: (([CGWindowID: NSImage]) -> Void)?
    ) async -> [CGWindowID: NSImage] {
        captureRequests.append(windows.map(\.windowID))
        return [:]
    }
}

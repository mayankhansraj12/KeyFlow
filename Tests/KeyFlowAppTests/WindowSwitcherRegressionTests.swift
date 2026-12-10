import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Window switcher regressions")
struct WindowSwitcherRegressionTests {
    @Test("A superseded session token can no longer update, finish, or cancel the switcher")
    func supersededTokenIsInert() throws {
        let fixture = SwitcherFixture(windowCount: 3)
        let first = try fixture.controller.begin(translationX: 0, translationY: 0)
        let second = try fixture.controller.begin(translationX: 0, translationY: 0)

        fixture.controller.cancel(first)
        fixture.controller.update(first, translationX: 0.5, translationY: 0)
        let staleActivated = try fixture.controller.finish(first, translationX: 0.5, translationY: 0)

        #expect(!staleActivated)
        #expect(fixture.presenter.hideCount == 1)
        #expect(fixture.catalog.activated.isEmpty)
        #expect(try fixture.controller.finish(second, translationX: 0, translationY: 0))
        // The stale update was ignored, so the frontmost (initial) window is activated.
        #expect(fixture.catalog.activated == [fixture.windows[0].windowID])
    }

    @Test("Finish reports that nothing was activated after cancel or a second finish")
    func finishReportsWhetherItActivated() throws {
        let fixture = SwitcherFixture(windowCount: 2)
        let cancelled = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.controller.cancel(cancelled)
        let cancelledActivated = try fixture.controller.finish(cancelled, translationX: 0, translationY: 0)

        let finished = try fixture.controller.begin(translationX: 0, translationY: 0)
        let firstFinish = try fixture.controller.finish(finished, translationX: 0, translationY: 0)
        let secondFinish = try fixture.controller.finish(finished, translationX: 0, translationY: 0)

        #expect(!cancelledActivated)
        #expect(firstFinish)
        #expect(!secondFinish)
        #expect(fixture.catalog.activated.count == 1)
    }

    @Test("Sleep, display sleep, and session resign close an open switcher without activating")
    func systemInterruptionsCloseSwitcher() throws {
        #expect(
            Set(WindowSwitcherInterruptionMonitor.notificationNames) == [
                NSWorkspace.willSleepNotification,
                NSWorkspace.screensDidSleepNotification,
                NSWorkspace.sessionDidResignActiveNotification,
            ]
        )
        for name in WindowSwitcherInterruptionMonitor.notificationNames {
            let center = NotificationCenter()
            let fixture = SwitcherFixture(windowCount: 2, center: center)
            let session = try fixture.controller.begin(translationX: 0, translationY: 0)

            center.post(name: name, object: nil)

            #expect(fixture.presenter.hideCount == 1, "\(name.rawValue) did not close the panel")
            #expect(fixture.controller.selectedWindowID == nil)
            #expect(try fixture.controller.finish(session, translationX: 0, translationY: 0) == false)
            #expect(fixture.catalog.activated.isEmpty)
        }
    }

    @Test("Holding the trackpad edge keeps stepping on a timer and stops after release")
    func heldEdgeRepeatsOnTimer() async throws {
        let fixture = SwitcherFixture(windowCount: 40, edgeRepeatInterval: .milliseconds(5))
        var preferences = WindowSwitcherPreferences.default
        preferences.navigationSpeed = 0.25
        fixture.controller.update(preferences: preferences)
        let session = try fixture.controller.begin(translationX: 0, translationY: 0)

        fixture.controller.update(session, translationX: 0.3, translationY: 0)
        let reachedEdge = await waitUntil { fixture.controller.selectedWindowID == fixture.windowID(atGridIndex: 19) }
        fixture.controller.update(session, translationX: 0.1, translationY: 0)
        let afterRelease = fixture.controller.selectedWindowID
        try await Task.sleep(for: .milliseconds(40))

        #expect(reachedEdge)
        #expect(afterRelease == fixture.windowID(atGridIndex: 18))
        #expect(fixture.controller.selectedWindowID == fixture.windowID(atGridIndex: 18))
        #expect(try fixture.controller.finish(session, translationX: 0.1, translationY: 0))
        #expect(fixture.catalog.activated == [fixture.windowID(atGridIndex: 18)])
    }

    @Test("Cached thumbnails are dropped once Screen Recording is not granted")
    func thumbnailCacheClearedWithoutScreenRecording() {
        let grant = ScreenRecordingGrant()
        let provider = WindowThumbnailProvider(screenCaptureAccess: { grant.isGranted })
        let window = makeSwitchableWindow(id: 81)
        cacheThumbnail(for: window, in: provider)

        let whileGranted = provider.cachedThumbnails(for: [window])
        grant.isGranted = false
        let whileRevoked = provider.cachedThumbnails(for: [window])
        let entriesAfterRevoke = provider.cacheEntryCount
        let bytesAfterRevoke = provider.cacheMemoryCost
        grant.isGranted = true

        #expect(whileGranted[81] != nil)
        #expect(whileRevoked.isEmpty)
        #expect(entriesAfterRevoke == 0)
        #expect(bytesAfterRevoke == 0)
        #expect(provider.cachedThumbnails(for: [window]).isEmpty)
    }

    @Test("Cached thumbnails expire by capture age even while they are read")
    func thumbnailCacheExpiresByCaptureAge() async throws {
        let provider = WindowThumbnailProvider(maximumCacheAge: .milliseconds(60), screenCaptureAccess: { true })
        let window = makeSwitchableWindow(id: 82)
        cacheThumbnail(for: window, in: provider)

        let deadline = ContinuousClock.now + .seconds(2)
        var lastRead = provider.cachedThumbnails(for: [window])
        while provider.cacheEntryCount != 0, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
            lastRead = provider.cachedThumbnails(for: [window])
        }

        #expect(provider.cacheEntryCount == 0)
        #expect(lastRead.isEmpty)
    }

    @Test("A switcher that never opened records one failure and no success")
    func failedBeginNeverRecordsSuccess() {
        let fixture = SwitcherFixture(windowCount: 0)
        let app = SwitcherAppModelFixture(controller: fixture.controller)

        app.sendBuiltIn(.horizontalBegan(translationX: 0.06, translationY: 0))
        app.sendBuiltIn(.horizontalChanged(translationX: 0.2, translationY: 0))
        app.sendBuiltIn(.horizontalEnded(translationX: 0.2, translationY: 0))

        #expect(app.model.activities.count == 1)
        #expect(app.model.activities.first?.outcome == .failed(WindowCatalogError.noWindows.localizedDescription))
        #expect(fixture.presenter.shows.isEmpty)
    }

    @Test("An interrupted built-in session ends without activation or a success record")
    func interruptedSessionRecordsNoSuccess() {
        let center = NotificationCenter()
        let fixture = SwitcherFixture(windowCount: 3, center: center)
        let app = SwitcherAppModelFixture(controller: fixture.controller)

        app.sendBuiltIn(.horizontalBegan(translationX: 0.06, translationY: 0))
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        app.sendBuiltIn(.horizontalEnded(translationX: 0.06, translationY: 0))

        #expect(fixture.catalog.activated.isEmpty)
        #expect(app.model.activities.isEmpty)
    }

    @Test("Built-in and custom switcher drivers cannot close or finish each other's sessions")
    func driversDoNotBreakEachOther() {
        let fixture = SwitcherFixture(windowCount: 3)
        let app = SwitcherAppModelFixture(controller: fixture.controller)

        // A custom cancel must not close the built-in session that superseded it.
        app.sendCustom(.began)
        app.sendBuiltIn(.horizontalBegan(translationX: 0.06, translationY: 0))
        app.sendCustom(.cancelled)
        app.sendBuiltIn(.horizontalEnded(translationX: 0.06, translationY: 0))
        let activatedByBuiltIn = fixture.catalog.activated.count

        // A superseded built-in finish must neither activate nor claim success.
        app.sendBuiltIn(.horizontalBegan(translationX: 0.06, translationY: 0))
        app.sendCustom(.began)
        app.sendBuiltIn(.horizontalEnded(translationX: 0.06, translationY: 0))
        let activatedAfterSupersededFinish = fixture.catalog.activated.count
        app.sendCustom(.ended)

        #expect(activatedByBuiltIn == 1)
        #expect(activatedAfterSupersededFinish == 1)
        #expect(fixture.catalog.activated.count == 2)
        #expect(
            app.model.activities.filter { $0.outcome == .succeeded }.map(\.mappingName)
                == ["Custom switcher", "Switch windows"]
        )
    }

    /// Returns as soon as `condition` holds; the ceiling only matters on a loaded machine.
    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return true
    }

    private func cacheThumbnail(for window: SwitchableWindow, in provider: WindowThumbnailProvider) {
        provider.cacheThumbnail(
            NSImage(size: NSSize(width: 4, height: 4)),
            byteCost: 64,
            windowID: window.windowID,
            processID: window.processID,
            title: window.title,
            bounds: window.bounds
        )
    }
}

@MainActor
private final class ScreenRecordingGrant {
    var isGranted = true
}

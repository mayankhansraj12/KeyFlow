import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

/// WS-3: window enumeration never blocks the main actor. `begin` returns before the window
/// list exists, movement is kept until it arrives, and a gesture that ends early waits only
/// briefly for it.
@MainActor
@Suite("Window switcher asynchronous listing")
struct WindowSwitcherAsyncListingTests {
    @Test("Begin returns before the window list exists and shows the panel when it arrives")
    func beginDoesNotWaitForTheList() throws {
        let fixture = ListingSwitcherFixture(windowCount: 3)

        let session = try fixture.controller.begin(translationX: 0, translationY: 0)
        let shownWhileListing = fixture.presenter.shows
        let listingWhileWaiting = fixture.controller.isListingWindows
        fixture.catalog.deliver()

        #expect(fixture.catalog.requests.count == 1)
        #expect(shownWhileListing.isEmpty)
        #expect(listingWhileWaiting)
        #expect(!fixture.controller.isListingWindows)
        #expect(fixture.presenter.shows == [3])
        #expect(fixture.controller.selectedWindowID == fixture.catalog.windows[0].windowID)
        #expect(try fixture.controller.finish(session, translationX: 0, translationY: 0))
        #expect(fixture.catalog.activated == [fixture.catalog.windows[0].windowID])
    }

    @Test("Movement received before the list arrives selects the same card as an immediate list")
    func earlyMovementIsAppliedOnArrival() throws {
        let reference = SwitcherFixture(windowCount: 7)
        let referenceSession = try reference.controller.begin(translationX: 0.01, translationY: 0)
        reference.controller.update(referenceSession, translationX: 0.21, translationY: 0)
        let expected = try #require(reference.controller.selectedWindowID)
        let fixture = ListingSwitcherFixture(windowCount: 7)

        let session = try fixture.controller.begin(translationX: 0.01, translationY: 0)
        fixture.controller.update(session, translationX: 0.12, translationY: 0)
        fixture.controller.update(session, translationX: 0.21, translationY: 0)
        fixture.catalog.deliver()

        #expect(expected != fixture.catalog.windows[0].windowID)
        #expect(fixture.controller.selectedWindowID == expected)
        #expect(try fixture.controller.finish(session, translationX: 0.21, translationY: 0))
        #expect(fixture.catalog.activated == [expected])
    }

    @Test("A gesture that ends before the list arrives activates the final translation's card")
    func finishWaitsForTheList() throws {
        let reference = SwitcherFixture(windowCount: 7)
        let referenceSession = try reference.controller.begin(translationX: 0, translationY: 0)
        reference.controller.update(referenceSession, translationX: -0.2, translationY: 0)
        let expected = try #require(reference.controller.selectedWindowID)
        let fixture = ListingSwitcherFixture(windowCount: 7)
        let recorder = FinishRecorder()

        let session = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.controller.update(session, translationX: -0.05, translationY: 0)
        fixture.controller.finish(session, translationX: -0.2, translationY: 0, completion: recorder.record)
        let resultsBeforeArrival = recorder.results
        fixture.catalog.deliver()

        #expect(resultsBeforeArrival.isEmpty)
        #expect(recorder.results == [.activated])
        #expect(fixture.catalog.activated == [expected])
        #expect(fixture.presenter.shows.isEmpty)
        #expect(fixture.presenter.hideCount == 0)
        #expect(fixture.controller.selectedWindowID == nil)
    }

    @Test("A list that misses the finish deadline closes the session without activating")
    func finishTimesOutCleanly() async throws {
        let fixture = ListingSwitcherFixture(windowCount: 3, finishTimeout: .milliseconds(20))
        let recorder = FinishRecorder()

        let session = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.controller.finish(session, translationX: 0.3, translationY: 0, completion: recorder.record)
        let resolved = await waitUntil { !recorder.results.isEmpty }
        fixture.catalog.deliver()

        #expect(resolved)
        #expect(recorder.results == [.notActivated])
        #expect(fixture.catalog.requests.first?.isCancelled == true)
        #expect(fixture.catalog.activated.isEmpty)
        #expect(fixture.presenter.shows.isEmpty)
        #expect(!fixture.controller.isListingWindows)
    }

    @Test("Cancel aborts the enumeration, and a late list neither shows nor activates")
    func cancelAbortsTheEnumeration() throws {
        let fixture = ListingSwitcherFixture(windowCount: 3)

        let session = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.controller.cancel(session)
        fixture.catalog.deliver()

        #expect(fixture.catalog.requests.first?.isCancelled == true)
        #expect(fixture.presenter.shows.isEmpty)
        #expect(fixture.presenter.hideCount == 0)
        #expect(try fixture.controller.finish(session, translationX: 0, translationY: 0) == false)
        #expect(fixture.catalog.activated.isEmpty)
    }

    @Test("The non-waiting finish closes a session that is still listing without activating")
    func synchronousFinishNeverWaits() throws {
        let fixture = ListingSwitcherFixture(windowCount: 3)

        let session = try fixture.controller.begin(translationX: 0, translationY: 0)
        let activated = try fixture.controller.finish(session, translationX: 0, translationY: 0)
        fixture.catalog.deliver()

        #expect(!activated)
        #expect(fixture.catalog.requests.first?.isCancelled == true)
        #expect(fixture.catalog.activated.isEmpty)
        #expect(fixture.presenter.shows.isEmpty)
    }

    @Test("A superseding session cancels the listing one and releases its waiting finish")
    func supersessionReleasesWaitingFinish() throws {
        let fixture = ListingSwitcherFixture(windowCount: 3)
        let recorder = FinishRecorder()

        let first = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.controller.finish(first, translationX: 0, translationY: 0, completion: recorder.record)
        let second = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.catalog.requests[0].complete(with: fixture.catalog.windows)
        let firstListArrivedLate = fixture.presenter.shows
        fixture.catalog.deliver()

        #expect(recorder.results == [.notActivated])
        #expect(fixture.catalog.requests[0].isCancelled)
        #expect(firstListArrivedLate.isEmpty)
        #expect(fixture.presenter.shows == [3])
        #expect(try fixture.controller.finish(second, translationX: 0, translationY: 0))
        #expect(fixture.catalog.activated.count == 1)
    }

    @Test("Sleep while listing releases a waiting finish without activating")
    func interruptionWhileListingReleasesFinish() throws {
        let center = NotificationCenter()
        let fixture = ListingSwitcherFixture(windowCount: 3, center: center)
        let recorder = FinishRecorder()

        let session = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.controller.finish(session, translationX: 0, translationY: 0, completion: recorder.record)
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        fixture.catalog.deliver()

        #expect(recorder.results == [.notActivated])
        #expect(fixture.catalog.activated.isEmpty)
        #expect(fixture.presenter.shows.isEmpty)
    }

    @Test("An empty list that arrives after begin is reported as a failure when the gesture ends")
    func emptyListFailsOnFinish() throws {
        let fixture = ListingSwitcherFixture(windowCount: 0)
        let waitingRecorder = FinishRecorder()
        let laterRecorder = FinishRecorder()

        let waiting = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.controller.finish(waiting, translationX: 0, translationY: 0, completion: waitingRecorder.record)
        fixture.catalog.deliver()
        let later = try fixture.controller.begin(translationX: 0, translationY: 0)
        fixture.catalog.deliver()
        fixture.controller.finish(later, translationX: 0, translationY: 0, completion: laterRecorder.record)

        let failure = FinishRecorder.Outcome.failed(WindowCatalogError.noWindows.localizedDescription)
        #expect(waitingRecorder.results == [failure])
        #expect(laterRecorder.results == [failure])
        #expect(fixture.presenter.shows.isEmpty)
    }

    @Test("Both drivers record an activation that completes after the gesture ended")
    func driversRecordDeferredActivation() {
        let fixture = ListingSwitcherFixture(windowCount: 3)
        let app = SwitcherAppModelFixture(controller: fixture.controller)

        app.sendBuiltIn(.horizontalBegan(translationX: 0.06, translationY: 0))
        app.sendBuiltIn(.horizontalEnded(translationX: 0.06, translationY: 0))
        let activitiesWhileWaiting = app.model.activities.count
        fixture.catalog.deliver()
        app.sendCustom(.began)
        app.sendCustom(.ended)
        fixture.catalog.deliver()

        #expect(activitiesWhileWaiting == 0)
        #expect(fixture.catalog.activated.count == 2)
        #expect(
            app.model.activities.filter { $0.outcome == .succeeded }.map(\.mappingName)
                == ["Custom switcher", "Switch windows"]
        )
    }

    @Test("A built-in finish still waiting is superseded by a custom session without a success record")
    func waitingBuiltInFinishIsSupersededByCustomDriver() {
        let fixture = ListingSwitcherFixture(windowCount: 3)
        let app = SwitcherAppModelFixture(controller: fixture.controller)

        app.sendBuiltIn(.horizontalBegan(translationX: 0.06, translationY: 0))
        app.sendBuiltIn(.horizontalEnded(translationX: 0.06, translationY: 0))
        app.sendCustom(.began)
        app.sendCustom(.ended)
        fixture.catalog.requests[0].complete(with: fixture.catalog.windows)
        fixture.catalog.deliver()

        #expect(fixture.catalog.activated.count == 1)
        #expect(app.model.activities.map(\.mappingName) == ["Custom switcher"])
        #expect(app.model.activities.first?.outcome == .succeeded)
    }

    @Test("The system catalog reads off the main thread and delivers on the main actor")
    func systemCatalogReadsOffTheMainThread() async {
        let probe = ReaderProbe()
        let entry = makeCatalogEntry(id: 91)
        let catalog = SystemWindowCatalog { _, _ in
            probe.recordRead(onMainThread: Thread.isMainThread)
            return [entry]
        }

        guard case let .pending(request) = catalog.enumerateWindows(scope: .standardApplications) else {
            Issue.record("The system catalog listed windows synchronously")
            return
        }
        var delivered: [CGWindowID] = []
        request.onCompletion { windows in delivered = windows.map(\.windowID) }
        let arrived = await waitUntil { !delivered.isEmpty }

        #expect(arrived)
        #expect(delivered == [91])
        #expect(probe.reads == [false])
    }

    @Test("Cancelling a system enumeration stops its reads and drops the late result")
    func systemCatalogCancellationDropsResult() async {
        let probe = ReaderProbe()
        let gate = DispatchSemaphore(value: 0)
        let entry = makeCatalogEntry(id: 92)
        let catalog = SystemWindowCatalog { _, cancellation in
            gate.wait()
            probe.recordCancellation(cancellation.isCancelled)
            return [entry]
        }

        guard case let .pending(request) = catalog.enumerateWindows(scope: .standardApplications) else {
            Issue.record("The system catalog listed windows synchronously")
            return
        }
        var delivered = false
        request.onCompletion { _ in delivered = true }
        request.cancel()
        gate.signal()
        let readFinished = await waitUntil { !probe.cancellations.isEmpty }
        try? await Task.sleep(for: .milliseconds(20))

        #expect(readFinished)
        #expect(probe.cancellations == [true])
        #expect(!delivered)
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

    private func makeCatalogEntry(id: CGWindowID) -> WindowCatalogEntry {
        let element = AXUIElementCreateApplication(getpid())
        return WindowCatalogEntry(
            windowID: id,
            processID: getpid(),
            title: "Window \(id)",
            applicationName: "Tests",
            bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
            applicationElement: element,
            windowElement: element,
            isMinimized: false,
            activatesApplicationOnly: false
        )
    }
}

/// A real controller whose catalog answers only when the test delivers the list.
@MainActor
private final class ListingSwitcherFixture {
    let catalog: ListingTestCatalog
    let presenter = SwitcherTestPresenter()
    let controller: WindowSwitcherController

    init(
        windowCount: Int,
        center: NotificationCenter = NotificationCenter(),
        finishTimeout: Duration = .seconds(60)
    ) {
        catalog = ListingTestCatalog(windowCount: windowCount)
        controller = WindowSwitcherController(
            catalog: catalog,
            thumbnails: InertSwitcherThumbnails(),
            presenter: presenter,
            interruptionCenter: center,
            edgeRepeatInterval: .seconds(60),
            finishTimeout: finishTimeout
        )
        controller.setEnabled(true)
    }
}

@MainActor
private final class ListingTestCatalog: WindowCataloging {
    let windows: [SwitchableWindow]
    private(set) var requests: [WindowEnumerationRequest] = []
    private(set) var activated: [CGWindowID] = []

    init(windowCount: Int) {
        windows = (0..<windowCount).map { makeSwitchableWindow(id: CGWindowID($0 + 1)) }
    }

    func enumerateWindows(scope _: WindowSwitcherWindowScope) -> WindowEnumeration {
        let request = WindowEnumerationRequest()
        requests.append(request)
        return .pending(request)
    }

    func activate(_ window: SwitchableWindow) throws {
        activated.append(window.windowID)
    }

    /// Delivers the list to the newest request, as the system catalog does on the main actor.
    func deliver() {
        requests.last?.complete(with: windows)
    }
}

@MainActor
private final class InertSwitcherThumbnails: WindowThumbnailProviding {
    func cachedThumbnails(for _: [SwitchableWindow]) -> [CGWindowID: NSImage] { [:] }

    func thumbnails(
        for _: [SwitchableWindow],
        onUpdate _: (([CGWindowID: NSImage]) -> Void)?
    ) async -> [CGWindowID: NSImage] { [:] }
}

@MainActor
private final class FinishRecorder {
    enum Outcome: Equatable {
        case activated
        case notActivated
        case failed(String)
    }

    private(set) var results: [Outcome] = []

    func record(_ result: Result<Bool, any Error>) {
        switch result {
        case let .success(activated): results.append(activated ? .activated : .notActivated)
        case let .failure(error): results.append(.failed(error.localizedDescription))
        }
    }
}

/// Written by the enumeration queue and read by the test on the main actor.
private final class ReaderProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var readValues: [Bool] = []
    private var cancellationValues: [Bool] = []

    var reads: [Bool] { lock.withLock { readValues } }
    var cancellations: [Bool] { lock.withLock { cancellationValues } }

    func recordRead(onMainThread: Bool) {
        lock.withLock { readValues.append(onMainThread) }
    }

    func recordCancellation(_ cancelled: Bool) {
        lock.withLock { cancellationValues.append(cancelled) }
    }
}

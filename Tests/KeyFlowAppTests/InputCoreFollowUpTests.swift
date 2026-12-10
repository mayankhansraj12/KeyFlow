import CoreGraphics
import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

@Suite("Input core follow-ups", .serialized)
@MainActor
struct InputCoreFollowUpTests {
    // MARK: IN-8 — the owning trackpad's geometry

    @Test("Another trackpad taking over the stream updates runtime and Studio geometry")
    func ownershipChangeReportsSurfaceAspectRatio() async throws {
        let factory = SurfaceReportingFactory()
        let monitor = GestureMonitor(makeProvider: factory.make)
        monitor.start()
        #expect(monitor.surfaceAspectRatio == 1.6)
        let first = try #require(factory.providers.first)

        first.reportSurface(1.2)
        await waitUntil { monitor.surfaceAspectRatio == 1.2 }
        #expect(monitor.inspectionRecognizer.surfaceAspectRatio == 1.2)
        #expect(monitor.normalRecognitionEngine.surfaceAspectRatio == 1.2)

        // A replaced provider's late report is ignored.
        monitor.provider.restart()
        #expect(monitor.surfaceAspectRatio == 1.6)
        first.reportSurface(2.0)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(monitor.surfaceAspectRatio == 1.6)
        factory.providers.last?.reportSurface(1.4)
        await waitUntil { monitor.surfaceAspectRatio == 1.4 }
        #expect(monitor.inspectionRecognizer.surfaceAspectRatio == 1.4)
    }

    @Test("Normal recognition adopts each frame's trackpad geometry in frame order")
    func framesCarryTheirTrackpadGeometry() {
        let engine = NormalGestureRecognitionEngine { _ in }
        engine.updateSurfaceAspectRatio(1.6)
        _ = engine.processSynchronously(RawTouchFrame(points: points(2), timestamp: 1, surfaceAspectRatio: 1.2))
        #expect(engine.surfaceAspectRatio == 1.2)
        // Synthetic frames that do not know their trackpad keep the geometry.
        _ = engine.processSynchronously(RawTouchFrame(points: [], timestamp: 1.1))
        #expect(engine.surfaceAspectRatio == 1.2)
    }

    // MARK: IN-11 — boundary-only capture for click-only counts

    @Test("Counts with only built-in click mappings capture boundaries, never movement")
    func clickOnlyCountsCaptureBoundaries() throws {
        let fixed = RawMultitouchCapturePolicy.normal(
            snapshot: .empty,
            fixedGestureContactCounts: [3, 4, 5],
            fixedGestureTriggers: [.threeFingerClick, .fourFingerClick, .fourFingerSwipeUp, .fiveFingerTap]
        )
        #expect(fixed.boundaryContactCounts == [3])
        #expect(fixed.movementContactCounts == [4, 5])

        let swipe = try CompiledGesture(
            displayName: "Swipe",
            fingerCountRange: 3...3,
            primitive: .translation(
                direction: .right,
                activationDistance: 0.05,
                minimumDirectionalAlignment: 0.85,
                maximumDuration: 1
            )
        )
        let withCustom = RawMultitouchCapturePolicy.normal(
            snapshot: try CompiledGestureSnapshot(generation: 1, gestures: [swipe]),
            fixedGestureContactCounts: [3],
            fixedGestureTriggers: [.threeFingerClick]
        )
        #expect(withCustom.boundaryContactCounts.isEmpty)
        #expect(withCustom.movementContactCounts == [3])

        let monitor = GestureMonitor()
        monitor.updateCustomGestureSnapshot(
            .empty,
            fixedGestureContactCounts: [3, 4],
            fixedGestureTriggers: [.threeFingerClick, .fourFingerTap]
        )
        #expect(monitor.normalCapturePolicy.boundaryContactCounts == [3])
        #expect(monitor.normalCapturePolicy.movementContactCounts == [4])
        // Without trigger information every fixed count keeps movement capture.
        monitor.updateCustomGestureSnapshot(.empty)
        #expect(monitor.normalCapturePolicy == .normal())
    }

    @Test("A physical-click definition captures still frames so its click prediction stays fresh")
    func clickDefinitionsCaptureStillFrames() throws {
        let policy = RawMultitouchCapturePolicy.normal(
            snapshot: try CompiledGestureSnapshot(generation: 1, gestures: [try clickGesture(fingerCount: 2)]),
            fixedGestureContactCounts: [],
            fixedGestureTriggers: []
        )
        #expect(policy.movementContactCounts == [2])
        #expect(policy.stationaryContactCounts == [2])
    }

    // MARK: CG-11 — progress-only updates stay off the main actor

    @Test("Progress-only custom updates do not cross to the main actor")
    func progressOnlyUpdatesAreNotPublished() {
        let id = UUID()
        let other = UUID()
        var publication = NormalGestureResultPublication()
        func possible(
            _ summaries: [GestureCandidateSummary],
            zone: GestureSurfaceZone = .center
        ) -> NormalGestureRecognitionResult {
            result(.possible(summaries), zone: zone)
        }

        let decisions = [
            possible([summary(id, progress: 0.1)]),
            possible([summary(id, progress: 0.5)]),
            possible([summary(id, progress: 0.6), summary(other)]),
            possible([summary(id, status: .committed), summary(other)]),
            possible([summary(id, status: .committed, progress: 1), summary(other)]),
            possible([summary(id, status: .committed), summary(other)], zone: .upperLeft),
            result(.committed(summary(id))),
            result(.noMatch),
            result(.noMatch),
            result(nil, contactCount: 0),
        ].map { publication.shouldPublish($0) }
        #expect(decisions == [true, false, true, true, false, true, true, true, false, true])
    }

    @Test("A resting Hold publishes its lifecycle, not one result per progress step")
    func holdProgressStaysOnTheRecognitionQueue() throws {
        let hold = try CompiledGesture(
            displayName: "Hold",
            fingerCountRange: 2...2,
            primitive: .hold(minimumDuration: 1, maximumMovement: 0.03, maximumDuration: 2)
        )
        let recorder = ResultRecorder()
        let released = DispatchSemaphore(value: 0)
        let engine = NormalGestureRecognitionEngine { result in
            recorder.append(result)
            if result.contactCount == 0 { released.signal() }
        }
        _ = engine.updateSnapshot(
            try CompiledGestureSnapshot(generation: 1, gestures: [hold]),
            fixedGestureContactCounts: [],
            lockUntilRelease: false,
            contactCount: 0
        )
        for index in 0..<30 {
            engine.enqueue(RawTouchFrame(points: points(2), timestamp: Double(index) / 50))
        }
        engine.enqueue(RawTouchFrame(points: [], timestamp: 0.7))

        #expect(released.wait(timeout: .now() + 2) == .success)
        let published = recorder.results
        #expect(published.count == 2)
        guard case let .possible(summaries)? = published.first?.customUpdate?.arbitration else {
            Issue.record("The lifecycle's first result is not a possible update")
            return
        }
        #expect(summaries.map(\.id) == [hold.id])
        #expect(engine.metricsSnapshot().processedFrames + engine.metricsSnapshot().coalescedFrames == 31)
    }

    // MARK: Helpers

    private func clickGesture(fingerCount: Int) throws -> CompiledGesture {
        try CompiledGesture(
            displayName: "Click",
            fingerCountRange: fingerCount...fingerCount,
            primitive: .physicalClick(maximumDuration: 0.5, maximumMovement: 0.04)
        )
    }

    private func summary(
        _ id: UUID,
        status: GesturePrimitiveStatus = .possible,
        progress: Double = 0
    ) -> GestureCandidateSummary {
        GestureCandidateSummary(id: id, displayName: "Candidate", status: status, progress: progress, specificity: 1)
    }

    private func result(
        _ arbitration: GestureArbitrationUpdate?,
        zone: GestureSurfaceZone = .center,
        contactCount: Int = 2
    ) -> NormalGestureRecognitionResult {
        NormalGestureRecognitionResult(
            generation: 1,
            contactCount: contactCount,
            customUpdate: arbitration.map {
                CustomGestureRuntimeUpdate(snapshotGeneration: 1, fingerCount: 2, initialZone: zone, arbitration: $0)
            },
            fixedEvents: []
        )
    }

    private func points(_ count: Int) -> [RawTouchPoint] {
        (0..<count).map {
            RawTouchPoint(identifier: Int32($0 + 1), state: 4, x: 0.4 + Double($0) * 0.05, y: 0.5, size: 1)
        }
    }

    /// Returns as soon as `condition` holds; the ceiling only matters on a loaded machine.
    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Condition was not satisfied before the test deadline")
    }
}

/// A provider that reports trackpad ownership changes like the native bridge.
private final class SurfaceReportingProvider: MultitouchProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var observer: (@Sendable (Double?) -> Void)?
    let availabilityIssue: MultitouchProviderIssue? = nil
    let lastStartIssue: MultitouchProviderIssue? = nil
    let isDeviceRunning = true
    let surfaceAspectRatio: Double? = 1.6

    func start() -> Bool { true }
    func stop() {}
    func updateCapturePolicy(_ policy: RawMultitouchCapturePolicy) {}

    func observeSurfaceAspectRatioChanges(_ handler: @escaping @Sendable (Double?) -> Void) {
        lock.withLock { observer = handler }
    }

    /// Reports from a background thread, as the frame thread does.
    func reportSurface(_ aspectRatio: Double?) {
        let observer = lock.withLock { self.observer }
        DispatchQueue.global().sync { observer?(aspectRatio) }
    }
}

@MainActor
private final class SurfaceReportingFactory {
    private(set) var providers: [SurfaceReportingProvider] = []

    var make: MultitouchProviderFactory {
        { [self] _, _ in
            let provider = SurfaceReportingProvider()
            providers.append(provider)
            return provider
        }
    }
}

private final class ResultRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [NormalGestureRecognitionResult] = []

    var results: [NormalGestureRecognitionResult] { lock.withLock { storage } }

    func append(_ result: NormalGestureRecognitionResult) { lock.withLock { storage.append(result) } }
}

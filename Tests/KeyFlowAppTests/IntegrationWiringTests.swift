import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Cross-area runtime wiring", .serialized)
struct IntegrationWiringTests {
    @Test("Snapshot consumers keep drifting taps as taps and survive threshold changes")
    func continuousConsumersReachTheFixedRecognizer() {
        let engine = NormalGestureRecognitionEngine { _ in }
        _ = engine.updateSnapshot(
            .empty,
            fixedGestureContactCounts: [3],
            fixedGestureTriggers: [.threeFingerTap],
            continuousConsumers: ContinuousGestureConsumers(mappedTriggers: [TriggerKind.threeFingerTap]),
            lockUntilRelease: false,
            contactCount: 0
        )
        #expect(driftingTapEvents(engine, startingAt: 0) == [.discrete(.threeFingerTap)])

        _ = engine.updateThresholds(.productionDefault, lockUntilRelease: false, contactCount: 0)
        #expect(driftingTapEvents(engine, startingAt: 10) == [.discrete(.threeFingerTap)])

        _ = engine.updateSnapshot(
            .empty,
            fixedGestureContactCounts: [3],
            fixedGestureTriggers: [.threeFingerTap, .threeFingerSwipeUp],
            continuousConsumers: ContinuousGestureConsumers(
                mappedTriggers: [TriggerKind.threeFingerTap, .threeFingerSwipeUp]
            ),
            lockUntilRelease: false,
            contactCount: 0
        )
        let withVolume = driftingTapEvents(engine, startingAt: 20)
        #expect(!withVolume.contains(.discrete(.threeFingerTap)))
        #expect(withVolume.last == .verticalEnded)
    }

    @Test("The provider's trackpad aspect ratio reaches runtime and Studio geometry")
    @MainActor
    func surfaceAspectRatioReachesCustomGestureGeometry() {
        let factory = FakeProviderFactory()
        factory.configure = { $0.surfaceAspectRatio = 1.6 }
        let monitor = GestureMonitor(makeProvider: factory.make)
        #expect(monitor.surfaceAspectRatio == GestureSurfaceAspect.square)

        monitor.start()
        #expect(monitor.surfaceAspectRatio == 1.6)
        #expect(monitor.inspectionRecognizer.surfaceAspectRatio == 1.6)

        monitor.applySurfaceAspectRatio(nil)
        #expect(monitor.surfaceAspectRatio == GestureSurfaceAspect.square)
        #expect(monitor.inspectionRecognizer.surfaceAspectRatio == GestureSurfaceAspect.square)
    }

    @Test("Recorded Studio features keep the aspect ratio they were measured with")
    func recordedFeaturesPreserveSurfaceAspectRatio() throws {
        let start = try GestureFrame(
            sequence: 1,
            timestamp: 0,
            contacts: [
                GestureFrameContact(identifier: 1, position: NormalizedPoint(x: 0.40, y: 0.5)),
                GestureFrameContact(identifier: 2, position: NormalizedPoint(x: 0.46, y: 0.5)),
            ]
        )
        var extractor = try GestureFeatureExtractor(initialFrame: start, surfaceAspectRatio: 1.6)
        let features = try extractor.update(with: start)
        let recorded = GestureRecordedFeature(features)

        #expect(recorded.surfaceAspectRatio == 1.6)
        #expect(recorded.featureVector.surfaceAspectRatio == 1.6)
    }

    @Test("Live Touch measures each lifecycle in the proportions of the trackpad that sent it")
    func liveTouchUsesTheFramesTrackpadProportions() {
        var projector = GestureLiveTouchProjector(sessionID: UUID())
        let points = [
            RawTouchPoint(identifier: 1, state: 4, x: 0.40, y: 0.5, size: 1),
            RawTouchPoint(identifier: 2, state: 4, x: 0.46, y: 0.5, size: 1),
        ]
        let fromDefault = projector.project(RawTouchFrame(points: points, timestamp: 0))
        _ = projector.project(RawTouchFrame(points: [], timestamp: 0.1))
        let fromExternal = projector.project(
            RawTouchFrame(points: points, timestamp: 0.2, surfaceAspectRatio: 1.4)
        )

        #expect(fromDefault.features?.surfaceAspectRatio == GestureSurfaceAspect.square)
        #expect(fromExternal.features?.surfaceAspectRatio == 1.4)
    }

    private func driftingTapEvents(
        _ engine: NormalGestureRecognitionEngine,
        startingAt start: TimeInterval
    ) -> [GestureRecognitionEvent] {
        let frames = [
            frame(count: 3, y: 0.50, timestamp: start),
            frame(count: 3, y: 0.51, timestamp: start + 0.05),
            frame(count: 0, y: 0, timestamp: start + 0.10),
        ]
        return frames.flatMap { engine.processSynchronously($0).fixedEvents }
    }

    private func frame(count: Int, y: CGFloat, timestamp: TimeInterval) -> RawTouchFrame {
        RawTouchFrame(
            points: (0..<count).map { index in
                RawTouchPoint(
                    identifier: Int32(index + 1),
                    state: 4,
                    x: 0.4 + CGFloat(index) * 0.03,
                    y: y,
                    size: 1
                )
            },
            timestamp: timestamp
        )
    }
}

import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@Suite("Gesture Studio Live Touch", .serialized)
@MainActor
struct GestureLiveTouchTests {
    @Test("Inspection is exclusive and restores normal routing on release")
    func exclusiveInspectionRoute() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let lease = try router.acquireInspection(sessionID: sessionID) { _ in }

        #expect(router.mode == .inspecting(sessionID: sessionID))
        #expect(throws: GestureInputRoutingError.sessionAlreadyActive) {
            try router.acquireInspection(sessionID: UUID()) { _ in }
        }
        #expect(throws: GestureInputRoutingError.sessionAlreadyActive) {
            try router.acquireCalibration(
                sessionID: UUID(),
                trial: try calibrationTrial()
            ) { _ in }
        }

        lease.finish()
        #expect(router.mode == .normal)
    }

    @Test("Projection uses stable session ordinals and preserves movement direction")
    func stableProjection() {
        let sessionID = UUID()
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        let first = projector.project(
            frame(
                timestamp: 1,
                contacts: [(91, 0.30), (72, 0.40), (44, 0.50), (18, 0.60)]
            )
        )
        let moved = projector.project(
            frame(
                timestamp: 1.05,
                contacts: [(18, 0.65), (44, 0.55), (72, 0.45), (91, 0.35)]
            )
        )

        #expect(first.contacts.map(\.ordinal) == [1, 2, 3, 4])
        #expect(moved.contacts.map(\.ordinal) == [1, 2, 3, 4])
        #expect(moved.features?.translation.x ?? 0 > 0)
        #expect(moved.features?.principalAxis == .horizontal)
        #expect(projector.project(frame(timestamp: 1.1, contacts: [])).phase == .released)
    }

    @Test("Live Touch visualizes one and two contacts without executing an action")
    func lowContactProjection() {
        var projector = GestureLiveTouchProjector(sessionID: UUID())
        let one = projector.project(frame(timestamp: 1, contacts: [(7, 0.35)]))
        let released = projector.project(frame(timestamp: 1.05, contacts: []))
        let two = projector.project(
            frame(timestamp: 2, contacts: [(11, 0.4), (12, 0.6)])
        )

        #expect(one.phase == .active)
        #expect(one.contacts.count == 1)
        #expect(one.features?.placementOrder == [1])
        #expect(released.phase == .released)
        #expect(two.phase == .active)
        #expect(two.contacts.count == 2)
        #expect(two.features?.placementOrder == [1, 2])
    }

    @Test("The publication gate is hard-capped and always forwards release")
    func boundedPublicationRate() {
        let sessionID = UUID()
        var gate = GestureLiveTouchPublicationGate(maximumFramesPerSecond: 60)
        var publicationCount = 0
        for index in 0..<120 {
            let snapshot = snapshot(
                sessionID: sessionID,
                sequence: UInt64(index + 1),
                timestamp: Double(index) / 120,
                phase: .active
            )
            if gate.shouldPublish(snapshot) { publicationCount += 1 }
        }
        let release = snapshot(
            sessionID: sessionID,
            sequence: 121,
            timestamp: 1,
            phase: .released
        )

        let didPublishRelease = gate.shouldPublish(release)
        #expect(didPublishRelease)
        #expect(publicationCount <= 60)
        #expect(publicationCount >= 48)
    }

    @Test("Inspection frames never execute fixed gesture callbacks")
    func monitorIsNonExecuting() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let lease = try router.acquireInspection(sessionID: sessionID) { _ in }
        let monitor = GestureMonitor(inputRouter: router)
        var actionCount = 0
        var snapshots: [GestureLiveTouchSnapshot] = []
        monitor.onGesture = { _ in actionCount += 1 }
        monitor.onVerticalGesture = { _ in actionCount += 1 }
        monitor.onHorizontalGesture = { _ in actionCount += 1 }
        monitor.onLiveTouchSnapshot = { snapshots.append($0) }
        try monitor.beginLiveTouch(sessionID: sessionID, maximumFramesPerSecond: 60)

        for index in 0..<120 {
            monitor.receive(
                frame(
                    timestamp: Double(index) / 120,
                    contacts: (1...4).map { (Int32($0), 0.35 + Double(index) / 2_000) }
                )
            )
        }
        #expect(router.setInspectionClickCapture(sessionID: sessionID, fingerCount: 4))
        #expect(
            monitor.handlePhysicalClick(
                fingerCount: 4,
                phase: .down,
                timestamp: 0.995
            )
        )
        monitor.receive(frame(timestamp: 1, contacts: []))

        #expect(actionCount == 0)
        #expect(snapshots.count <= 62)
        #expect(snapshots.last?.phase == .released)
        lease.finish()
        monitor.finishLiveTouch(sessionID: sessionID)
    }

    @Test("Closing inspection with contacts down blocks normal input until full release")
    func inspectionExitReleaseBarrier() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let lease = try router.acquireInspection(sessionID: sessionID) { _ in }
        let monitor = GestureMonitor(inputRouter: router)
        var horizontalEvents: [GestureRecognitionEvent] = []
        monitor.onHorizontalGesture = { horizontalEvents.append($0) }
        try monitor.beginLiveTouch(sessionID: sessionID, maximumFramesPerSecond: 60)
        monitor.receive(
            frame(
                timestamp: 0,
                contacts: (1...4).map { (Int32($0), 0.4) }
            )
        )

        lease.finish()
        monitor.finishLiveTouch(sessionID: sessionID)
        monitor.receive(
            frame(
                timestamp: 0.1,
                contacts: (1...4).map { (Int32($0), 0.5) }
            )
        )
        monitor.receive(frame(timestamp: 0.2, contacts: []))
        #expect(horizontalEvents.isEmpty)

        monitor.receive(
            frame(
                timestamp: 1,
                contacts: (1...4).map { (Int32($0), 0.4) }
            )
        )
        monitor.receive(
            frame(
                timestamp: 1.1,
                contacts: (1...4).map { (Int32($0), 0.5) }
            )
        )
        #expect(horizontalEvents.contains { if case .horizontalBegan = $0 { true } else { false } })
    }

    @Test("Trails sample at thirty hertz, remain bounded, and clear on release")
    func boundedTrails() {
        let sessionID = UUID()
        var accumulator = GestureLiveTouchTrailAccumulator()
        var trails: [Int: [NormalizedPoint]] = [:]
        for index in 0..<300 {
            trails = accumulator.update(
                with: snapshot(
                    sessionID: sessionID,
                    sequence: UInt64(index + 1),
                    timestamp: Double(index) / 60,
                    phase: .active
                )
            )
        }

        #expect(trails[1]?.count ?? 0 <= GestureLiveTouchTrailAccumulator.maximumPointCount)
        #expect(trails[1]?.count ?? 0 >= 50)
        #expect(
            accumulator.update(
                with: snapshot(
                    sessionID: sessionID,
                    sequence: 301,
                    timestamp: 5,
                    phase: .released
                )
            ).isEmpty
        )
    }

    @Test("Surface projection follows physical left, right, up, and down")
    func surfaceDirection() {
        let size = CGSize(width: 500, height: 300)
        let center = GestureSurfaceProjection.displayPoint(
            NormalizedPoint(x: 0.5, y: 0.5),
            size: size
        )
        let right = GestureSurfaceProjection.displayPoint(
            NormalizedPoint(x: 0.7, y: 0.5),
            size: size
        )
        let up = GestureSurfaceProjection.displayPoint(
            NormalizedPoint(x: 0.5, y: 0.7),
            size: size
        )

        #expect(right.x > center.x)
        #expect(up.y < center.y)
    }

    @Test("Live projection remains allocation-bounded within its hot-path budget")
    func performanceBudgetLiveProjection() {
        var projector = GestureLiveTouchProjector(sessionID: UUID())
        var lastSnapshot: GestureLiveTouchSnapshot?
        let start = ContinuousClock.now

        for index in 0..<10_000 {
            lastSnapshot = projector.project(
                frame(
                    timestamp: Double(index) / 120,
                    contacts: (1...5).map {
                        (Int32($0), 0.35 + Double(index % 10) * 0.001)
                    }
                )
            )
        }
        let elapsed = ContinuousClock.now - start

        #expect(lastSnapshot?.contacts.count == 5)
        #expect(lastSnapshot?.sequence == 10_000)
        #expect(elapsed < wallClockBudget(.milliseconds(500)))
    }

    @Test("The virtual trackpad renders without a screen-capture dependency")
    func virtualTrackpadRendering() {
        let content = VirtualTrackpadView(
            snapshot: snapshot(
                sessionID: UUID(),
                sequence: 1,
                timestamp: 0,
                phase: .active
            ),
            trails: [
                1: [
                    NormalizedPoint(x: 0.4, y: 0.4),
                    NormalizedPoint(x: 0.5, y: 0.5),
                ]
            ],
            showsTrails: true,
            accessibilityDescription: "One contact"
        )
        .frame(width: 600, height: 370)

        #expect(ImageRenderer(content: content).cgImage != nil)
    }

    @Test("Runtime blocks every action for the complete inspection lease")
    func runtimeIsolation() throws {
        let runtime = AppRuntimeController(syntheticMarker: 984)
        var settings = GestureSettings.default
        settings.mute = .init(isEnabled: true, trigger: .fourFingerTap)
        settings.volumeAdjustment = .init(isEnabled: true, trigger: .fourFinger)
        settings.interactiveWindowSwitcherEnabled = true
        runtime.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))

        var actions = 0
        runtime.onMapping = { _ in actions += 1 }
        runtime.onContinuousVolume = { _, _ in actions += 1 }
        runtime.onInteractiveWindowSwitcher = { _, _ in actions += 1 }
        let session = try runtime.beginGestureInspection(
            sessionID: UUID(),
            maximumFramesPerSecond: 60
        )

        runtime.receiveGesture(.fourFingerTap)
        runtime.receiveVerticalGesture(.verticalChanged(fingerCount: 4, deltaY: 0.2))
        runtime.receiveHorizontalGesture(.horizontalBegan(translationX: 0.2, translationY: 0))
        #expect(actions == 0)

        session.finish()
        runtime.receiveGesture(.fourFingerTap)
        #expect(actions == 1)
    }

    private func snapshot(
        sessionID: UUID,
        sequence: UInt64,
        timestamp: TimeInterval,
        phase: GestureLiveTouchPhase
    ) -> GestureLiveTouchSnapshot {
        GestureLiveTouchSnapshot(
            sessionID: sessionID,
            sequence: sequence,
            timestamp: timestamp,
            phase: phase,
            contacts: phase == .active
                ? [
                    GestureLiveTouchContact(
                        ordinal: 1,
                        position: NormalizedPoint(x: 0.5, y: 0.5),
                        normalizedSize: 0.5
                    )
                ] : [],
            features: nil,
            engineState: .idle,
            candidates: []
        )
    }

    private func frame(
        timestamp: TimeInterval,
        contacts: [(identifier: Int32, x: Double)]
    ) -> RawTouchFrame {
        RawTouchFrame(
            points: contacts.map {
                RawTouchPoint(
                    identifier: $0.identifier,
                    state: 4,
                    x: $0.x,
                    y: 0.5,
                    size: 0.5
                )
            },
            timestamp: timestamp
        )
    }

    private func calibrationTrial() throws -> GestureCalibrationTrial {
        try GestureCalibrationTrial(kind: .tap, expectedFingerCount: 4)
    }
}

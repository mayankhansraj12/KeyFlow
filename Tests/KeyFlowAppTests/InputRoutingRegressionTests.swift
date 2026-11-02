import CoreGraphics
import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

@Suite("Input routing regressions", .serialized)
@MainActor
struct InputRoutingRegressionTests {
    @Test("Inspection lets native clicks through unless a recording captures that finger count")
    func inspectionClickCapture() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let lease = try router.acquireInspection(sessionID: sessionID) { _ in }
        let monitor = GestureMonitor(inputRouter: router)
        var snapshots: [GestureLiveTouchSnapshot] = []
        monitor.onLiveTouchSnapshot = { snapshots.append($0) }
        try monitor.beginLiveTouch(sessionID: sessionID, maximumFramesPerSecond: 60)
        monitor.receive(frame(timestamp: 1, x: 0.4, count: 1))

        #expect(!monitor.handlePhysicalClick(fingerCount: 1, phase: .down, timestamp: 1.01))
        #expect(snapshots.last?.features?.physicalClickPhase == .down)
        #expect(!monitor.handlePhysicalClick(fingerCount: 4, phase: .down, timestamp: 1.02))

        #expect(router.setInspectionClickCapture(sessionID: sessionID, fingerCount: 2))
        #expect(!monitor.handlePhysicalClick(fingerCount: 1, phase: .down, timestamp: 1.03))
        #expect(monitor.handlePhysicalClick(fingerCount: 2, phase: .down, timestamp: 1.04))
        #expect(monitor.handlePhysicalClick(fingerCount: 2, phase: .up, timestamp: 1.05))

        lease.finish()
        monitor.finishLiveTouch(sessionID: sessionID)
        #expect(router.inspectionClickCaptureFingerCount == nil)
        let next = try router.acquireInspection(sessionID: UUID()) { _ in }
        #expect(router.inspectionClickCaptureFingerCount == nil)
        #expect(!router.setInspectionClickCapture(sessionID: sessionID, fingerCount: 2))
        next.finish()
    }

    @Test("A click is consumed only while a custom click candidate can still commit")
    func clickConsumptionRequiresLiveCandidate() {
        let definition = clickDefinition(fingerCount: 2)
        let monitor = GestureMonitor()
        var updates: [CustomGestureRuntimeUpdate] = []
        monitor.onCustomGesture = { updates.append($0) }
        monitor.updateCustomGestureSnapshot(
            snapshot(definition, revision: 30).compiledCustomGestures.snapshot,
            fixedGestureContactCounts: []
        )

        monitor.receive(frame(timestamp: 1, x: 0.4, count: 2))
        #expect(monitor.handlePhysicalClick(fingerCount: 2, phase: .down, timestamp: 1.02))
        #expect(monitor.handlePhysicalClick(fingerCount: 2, phase: .up, timestamp: 1.04))
        monitor.receive(frame(timestamp: 1.1, x: nil, count: 2))
        #expect(updates.filter { $0.arbitration.committedID == definition.id }.count == 1)

        // Scrolling first fails the click candidate; the click reaches the system.
        updates.removeAll()
        monitor.receive(frame(timestamp: 2, x: 0.4, count: 2))
        monitor.receive(frame(timestamp: 2.1, x: 0.5, count: 2))
        #expect(!monitor.handlePhysicalClick(fingerCount: 2, phase: .down, timestamp: 2.12))
        monitor.receive(frame(timestamp: 2.2, x: nil, count: 2))

        // So does a click after one of the two fingers lifted.
        monitor.receive(frame(timestamp: 3, x: 0.4, count: 2))
        monitor.receive(frame(timestamp: 3.05, x: 0.4, count: 1))
        #expect(!monitor.handlePhysicalClick(fingerCount: 2, phase: .down, timestamp: 3.08))
        monitor.receive(frame(timestamp: 3.1, x: nil, count: 1))
        #expect(!updates.contains { $0.arbitration.committedID == definition.id })
    }

    @Test("A click without its own timestamp is stamped in the touch-frame clock")
    func clickTimestampsUseFrameClock() {
        let gate = GesturePhysicalClickGate(router: GestureInputRouter())
        #expect(gate.frameTimestamp(hostTime: 50) == nil)
        gate.observeFrame(timestamp: 3, hostTime: 1_000)
        #expect(gate.frameTimestamp(hostTime: 1_000.25) == 3.25)

        let definition = clickDefinition(fingerCount: 4)
        let monitor = GestureMonitor()
        var updates: [CustomGestureRuntimeUpdate] = []
        monitor.onCustomGesture = { updates.append($0) }
        monitor.updateCustomGestureSnapshot(
            snapshot(definition, revision: 31).compiledCustomGestures.snapshot
        )
        monitor.receive(frame(timestamp: 1, x: 0.4, count: 4))
        #expect(monitor.handlePhysicalClick(fingerCount: 4, phase: .down))

        let committed = updates.first { $0.arbitration.committedID == definition.id }
        #expect(abs((committed?.motion?.timestamp ?? -1) - 1) < 1)
        #expect(abs((committed?.motion?.elapsed ?? -1)) < 1)
    }

    @Test("One physical tap never fires both a custom and a built-in action")
    func customWinnerSuppressesFixedTap() {
        let definition = tapDefinition()
        let monitor = GestureMonitor()
        var updates: [CustomGestureRuntimeUpdate] = []
        var discrete: [TriggerKind] = []
        monitor.onCustomGesture = { updates.append($0) }
        monitor.onGesture = { discrete.append($0) }
        monitor.updateCustomGestureSnapshot(
            snapshot(definition, revision: 32).compiledCustomGestures.snapshot,
            fixedGestureContactCounts: [4],
            fixedGestureTriggers: [.fourFingerTap]
        )

        monitor.receive(frame(timestamp: 1, x: 0.4, count: 4))
        monitor.receive(frame(timestamp: 1.1, x: nil, count: 4))

        #expect(updates.contains { $0.arbitration.endedID == definition.id })
        #expect(discrete.isEmpty)
    }

    @Test("An acting built-in gesture cancels a custom gesture on the same contacts")
    func fixedWinnerSuppressesCustomGesture() {
        let definition = swipeUpDefinition()
        var outcomes: [Bool] = []
        for triggers in [Set<TriggerKind>(), [.fourFingerSwipeUp, .fourFingerSwipeDown]] {
            let monitor = GestureMonitor()
            var committed = false
            var vertical = 0
            monitor.onCustomGesture = { committed = committed || $0.arbitration.hasWinner }
            monitor.onVerticalGesture = { _ in vertical += 1 }
            monitor.updateCustomGestureSnapshot(
                snapshot(definition, revision: 33).compiledCustomGestures.snapshot,
                fixedGestureContactCounts: [4],
                fixedGestureTriggers: triggers
            )
            for (index, y) in [0.4, 0.42, 0.46, 0.52, 0.6].enumerated() {
                monitor.receive(frame(timestamp: 1 + Double(index) * 0.05, x: 0.4, y: y, count: 4))
            }
            monitor.receive(frame(timestamp: 1.3, x: nil, count: 4))
            #expect(vertical > 0)
            outcomes.append(committed)
        }

        #expect(outcomes == [true, false])
    }

    @Test("A stale terminal result still closes the switcher and releases the contact latch")
    func staleTerminalResultsApply() {
        let monitor = GestureMonitor()
        var horizontal: [GestureRecognitionEvent] = []
        var latch = GestureContactLatch()
        monitor.onHorizontalGesture = { horizontal.append($0) }
        monitor.onGestureContactStateChanged = { latch = $0 }
        monitor.receive(frame(timestamp: 0, x: 0.4, count: 4))
        monitor.receive(frame(timestamp: 0.05, x: 0.42, count: 4))
        #expect(horizontal.contains { if case .horizontalBegan = $0 { true } else { false } })
        #expect(latch.activeFingerCount == 4)

        monitor.receiveNormalRecognition(
            NormalGestureRecognitionResult(
                generation: .max,
                contactCount: 0,
                customUpdate: nil,
                fixedEvents: [.horizontalEnded(translationX: 0.1, translationY: 0), .discrete(.fourFingerTap)]
            )
        )

        #expect(horizontal.last == .horizontalCancelled)
        #expect(!horizontal.contains { if case .horizontalEnded = $0 { true } else { false } })
        #expect(latch.activeFingerCount == 0)
    }

    @Test("Discarding the mailbox for a generation bump keeps a pending release")
    func mailboxKeepsPendingRelease() {
        var mixed = NormalGestureFrameMailbox(capacity: 8)
        _ = mixed.offer(frame(timestamp: 0, x: 0.4, count: 4))
        _ = mixed.offer(frame(timestamp: 1, x: nil, count: 4))
        _ = mixed.offer(frame(timestamp: 2, x: 0.4, count: 3))
        var touching = NormalGestureFrameMailbox(capacity: 8)
        _ = touching.offer(frame(timestamp: 0, x: 0.4, count: 4))
        var idle = NormalGestureFrameMailbox(capacity: 8)

        let mixedDown = mixed.discardRetainingRelease()
        let touchingDown = touching.discardRetainingRelease()
        let idleDown = idle.discardRetainingRelease()

        #expect(mixedDown == true)
        #expect(mixed.frames.map(\.timestamp) == [1, 2])
        #expect(touchingDown == true)
        #expect(touching.frames.isEmpty)
        #expect(idleDown == nil)
    }

    @Test("A bump right after a release the main actor has not seen does not lock the next gesture")
    func bumpUsesEngineContactKnowledge() {
        let engine = NormalGestureRecognitionEngine { _ in }
        _ = engine.updateSnapshot(
            .empty,
            fixedGestureContactCounts: [4],
            lockUntilRelease: false,
            contactCount: 0
        )
        _ = engine.processSynchronously(frame(timestamp: 0, x: 0.4, count: 4))
        _ = engine.processSynchronously(frame(timestamp: 0.1, x: nil, count: 4))

        _ = engine.updateSnapshot(
            .empty,
            fixedGestureContactCounts: [4],
            lockUntilRelease: true,
            contactCount: 4
        )
        _ = engine.processSynchronously(frame(timestamp: 1, x: 0.4, count: 4))
        let moved = engine.processSynchronously(frame(timestamp: 1.1, x: 0.48, count: 4))

        #expect(moved.fixedEvents.contains { if case .horizontalBegan = $0 { true } else { false } })
    }

    @Test("A generation bump with contacts down stops classifying that lifecycle")
    func bumpAbandonsContactLifecycle() {
        let monitor = GestureMonitor()
        var latch = GestureContactLatch()
        monitor.onGestureContactStateChanged = { latch = $0 }
        monitor.receive(frame(timestamp: 0, x: 0.4, count: 4))
        #expect(latch.activeFingerCount == 4)

        monitor.updateCustomGestureSnapshot(.empty)
        #expect(latch.activeFingerCount == 0)
        monitor.receive(frame(timestamp: 0.1, x: 0.4, count: 3))
        #expect(latch.activeFingerCount == 0)
        monitor.receive(frame(timestamp: 0.2, x: nil, count: 3))
        monitor.receive(frame(timestamp: 1, x: 0.4, count: 4))
        #expect(latch.activeFingerCount == 4)
    }

    @Test("Frames an exclusive route queued are dropped once normal mode resumes")
    func staleExclusiveFramesAreDropped() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let lease = try router.acquireInspection(sessionID: sessionID) { _ in }
        let monitor = GestureMonitor(inputRouter: router)
        var horizontal: [GestureRecognitionEvent] = []
        monitor.onHorizontalGesture = { horizontal.append($0) }
        try monitor.beginLiveTouch(sessionID: sessionID, maximumFramesPerSecond: 60)
        monitor.receiveExclusiveFrame(frame(timestamp: 0, x: 0.4, count: 4))
        lease.finish()
        monitor.finishLiveTouch(sessionID: sessionID)
        let processed = monitor.normalRecognitionMetrics().processedFrames

        monitor.receiveExclusiveFrame(frame(timestamp: 0.1, x: 0.5, count: 4))
        #expect(monitor.normalRecognitionMetrics().processedFrames == processed)

        // The route's own release still ends the release barrier.
        monitor.receiveExclusiveFrame(frame(timestamp: 0.2, x: nil, count: 4))
        monitor.receive(frame(timestamp: 1, x: 0.4, count: 4))
        monitor.receive(frame(timestamp: 1.1, x: 0.48, count: 4))
        #expect(horizontal.contains { if case .horizontalBegan = $0 { true } else { false } })
    }

    @Test("A touch with entirely new contacts cancels a lifecycle whose release was missed")
    func missedReleaseCancelsStaleLifecycle() {
        let engine = NormalGestureRecognitionEngine { _ in }
        _ = engine.updateSnapshot(
            .empty,
            fixedGestureContactCounts: [4],
            fixedGestureTriggers: [.fourFingerHorizontalSwipe],
            lockUntilRelease: false,
            contactCount: 0
        )
        _ = engine.processSynchronously(frame(timestamp: 0, x: 0.4, count: 4))
        let began = engine.processSynchronously(frame(timestamp: 0.1, x: 0.48, count: 4))
        #expect(began.fixedEvents.contains { if case .horizontalBegan = $0 { true } else { false } })

        let unrelated = engine.processSynchronously(
            RawTouchFrame(
                points: [RawTouchPoint(identifier: 40, state: 4, x: 0.6, y: 0.5, size: 0.5)],
                timestamp: 5
            )
        )
        let released = engine.processSynchronously(frame(timestamp: 5.1, x: nil, count: 1))

        #expect(unrelated.fixedEvents == [.horizontalCancelled])
        #expect(!released.fixedEvents.contains { if case .horizontalEnded = $0 { true } else { false } })
    }

    private func snapshot(_ definition: CustomGestureDefinition, revision: Int) -> RuntimeSnapshot {
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        return RuntimeSnapshot(
            configuration: KeyFlowConfiguration(revision: revision, gestureSettings: settings)
        )
    }

    private func clickDefinition(fingerCount: Int) -> CustomGestureDefinition {
        definition(
            name: "\(fingerCount)-Finger Click",
            fingerCount: fingerCount,
            stage: CustomGestureStage(
                primitive: .physicalClick(maximumMovement: 0.04),
                maximumDuration: 0.5
            )
        )
    }

    private func tapDefinition() -> CustomGestureDefinition {
        definition(
            name: "Four-Finger Tap",
            fingerCount: 4,
            stage: CustomGestureStage(primitive: .tap(maximumMovement: 0.03), maximumDuration: 0.5)
        )
    }

    private func swipeUpDefinition() -> CustomGestureDefinition {
        definition(
            name: "Four-Finger Up",
            fingerCount: 4,
            stage: CustomGestureStage(
                primitive: .translation(
                    direction: .up,
                    activationDistance: 0.06,
                    minimumDirectionalAlignment: 0.86
                )
            )
        )
    }

    private func definition(
        name: String,
        fingerCount: Int,
        stage: CustomGestureStage
    ) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: name,
            fingerRange: CustomGestureFingerRange(minimum: fingerCount, maximum: fingerCount),
            stages: [stage],
            action: .supported(ActionDefinition(kind: .playPause, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            revision: 1
        )
    }

    private func frame(
        timestamp: TimeInterval,
        x: Double?,
        y: Double = 0.48,
        count: Int
    ) -> RawTouchFrame {
        RawTouchFrame(
            points: x.map { coordinate in
                (1...count).map { index in
                    RawTouchPoint(
                        identifier: Int32(index),
                        state: 4,
                        x: coordinate + Double(index) * 0.03,
                        y: y + Double(index % 2) * 0.02,
                        size: 0.5
                    )
                }
            } ?? [],
            timestamp: timestamp
        )
    }
}

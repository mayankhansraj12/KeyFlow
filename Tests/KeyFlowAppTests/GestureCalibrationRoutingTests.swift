import AppKit
import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@Suite("Gesture calibration input routing", .serialized)
@MainActor
struct GestureCalibrationRoutingTests {
    @Test("Calibration routing is exclusive, updateable, and idempotently released")
    func exclusiveLease() throws {
        let router = GestureInputRouter()
        let recorder = FinishRecorder()
        let sessionID = UUID()
        let tap = try trial(kind: .tap)
        let lease = try router.acquireCalibration(sessionID: sessionID, trial: tap) {
            recorder.record($0)
        }

        #expect(
            router.mode
                == .calibrating(
                    sessionID: sessionID,
                    trialID: tap.id,
                    trialKind: .tap,
                    expectedFingerCount: 4
                )
        )
        #expect(throws: GestureInputRoutingError.sessionAlreadyActive) {
            try router.acquireCalibration(sessionID: UUID(), trial: tap) { _ in }
        }

        let neutral = try trial(kind: .neutralContacts)
        #expect(lease.update(trial: neutral))
        #expect(router.calibrationKeyboardPolicy?.suppressesSystemGestures == false)
        lease.finish()
        lease.finish()

        #expect(router.mode == .normal)
        #expect(recorder.sessionIDs == [sessionID])
        #expect(!lease.update(trial: tap))
    }

    @Test("Lease deinitialization restores normal mode without polling")
    func leaseDeinitialization() throws {
        let router = GestureInputRouter()
        let recorder = FinishRecorder()
        let sessionID = UUID()
        var lease: GestureInputRoutingLease? = try router.acquireCalibration(
            sessionID: sessionID,
            trial: trial(kind: .tap)
        ) { recorder.record($0) }

        #expect(lease != nil)
        #expect(router.mode != .normal)
        lease = nil

        #expect(router.mode == .normal)
        #expect(recorder.sessionIDs == [sessionID])
    }

    @Test("Calibration frames never reach normal mapping callbacks")
    func nonExecutingMonitorRoute() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let verticalTrial = try trial(kind: .verticalSweep, direction: .up)
        let lease = try router.acquireCalibration(
            sessionID: sessionID,
            trial: verticalTrial
        ) { _ in }
        let monitor = GestureMonitor(inputRouter: router)
        var discreteCount = 0
        var verticalCount = 0
        var horizontalCount = 0
        monitor.onGesture = { _ in discreteCount += 1 }
        monitor.onVerticalGesture = { _ in verticalCount += 1 }
        monitor.onHorizontalGesture = { _ in horizontalCount += 1 }
        try monitor.beginCalibrationTrial(sessionID: sessionID, trial: verticalTrial)

        monitor.receive(frame(timestamp: 1.00, count: 4, x: 0.50, y: 0.50))
        monitor.receive(frame(timestamp: 1.05, count: 4, x: 0.50, y: 0.51))
        monitor.receive(frame(timestamp: 1.10, count: 4, x: 0.50, y: 0.52))
        monitor.receive(frame(timestamp: 1.15, count: 4, x: 0.50, y: 0.53))
        monitor.receive(frame(timestamp: 1.20, count: 0, x: 0.50, y: 0.53))

        let measurement = try monitor.calibrationMeasurement(sessionID: sessionID)
        #expect(discreteCount == 0)
        #expect(verticalCount == 0)
        #expect(horizontalCount == 0)
        #expect(measurement.frames.count == 5)
        #expect(
            measurement.observedEvents.contains {
                if case .verticalChanged = $0.event { return true }
                return false
            }
        )
        #expect(measurement.observedEvents.last?.event == .verticalEnded)

        lease.finish()
        monitor.finishCalibration(sessionID: sessionID)
        #expect(router.mode == .normal)
    }

    @Test("Runtime defense-in-depth blocks every gesture action during calibration")
    func runtimeActionIsolation() throws {
        let runtime = AppRuntimeController(syntheticMarker: 980)
        var settings = GestureSettings.default
        settings.mute = .init(isEnabled: true, trigger: .fourFingerTap)
        settings.volumeAdjustment = .init(isEnabled: true, trigger: .fourFinger)
        settings.interactiveWindowSwitcherEnabled = true
        runtime.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))

        var mappings = 0
        var volume = 0
        var switcher = 0
        runtime.onMapping = { _ in mappings += 1 }
        runtime.onContinuousVolume = { _, _ in volume += 1 }
        runtime.onInteractiveWindowSwitcher = { _, _ in switcher += 1 }

        let session = try runtime.beginGestureCalibration(
            sessionID: UUID(),
            trial: trial(kind: .tap)
        )
        runtime.receiveGesture(.fourFingerTap)
        runtime.receiveVerticalGesture(.verticalChanged(fingerCount: 4, deltaY: 0.3))
        runtime.receiveHorizontalGesture(.horizontalBegan(translationX: 0.1, translationY: 0))

        #expect(mappings == 0)
        #expect(volume == 0)
        #expect(switcher == 0)
        #expect(throws: GestureInputRoutingError.sessionAlreadyActive) {
            try runtime.beginGestureCalibration(
                sessionID: UUID(),
                trial: trial(kind: .tap)
            )
        }

        session.finish()
        runtime.receiveGesture(.fourFingerTap)
        #expect(mappings == 1)
    }

    @Test("Calibration keyboard policy suppresses only its expected system gesture")
    func keyboardPolicy() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let lease = try router.acquireCalibration(
            sessionID: sessionID,
            trial: trial(kind: .tap)
        ) { _ in }
        let phases = ClickPhaseRecorder()
        let engine = KeyboardEngine(
            syntheticMarker: 981,
            onMatch: { _ in phases.recordMapping() },
            onStatus: { _ in },
            onGestureClick: { _, _ in
                phases.recordNormalClick()
                return false
            },
            onCalibrationClick: { event in
                phases.record(event.phase, fingerCount: event.fingerCount)
                return true
            }
        )
        engine.setCalibrationInputPolicy(router.calibrationKeyboardPolicy)
        engine.setGestureContactCount(4)

        guard
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
            let systemGesture = CGEventType(rawValue: 18),
            let down = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDown,
                mouseCursorPosition: .zero,
                mouseButton: .left
            ),
            let up = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseUp,
                mouseCursorPosition: .zero,
                mouseButton: .left
            )
        else {
            Issue.record("Could not create input events")
            return
        }

        #expect(engine.handle(type: systemGesture, event: event) == nil)
        #expect(engine.handle(type: .leftMouseDown, event: down) == nil)
        #expect(engine.handle(type: .leftMouseUp, event: up) == nil)
        #expect(
            phases.values
                == [
                    ClickPhaseValue(phase: .down, fingerCount: 4),
                    ClickPhaseValue(phase: .up, fingerCount: 4),
                ]
        )
        #expect(phases.normalClickCount == 0)
        #expect(phases.mappingCount == 0)

        let neutral = try trial(kind: .neutralContacts)
        #expect(lease.update(trial: neutral))
        engine.setCalibrationInputPolicy(router.calibrationKeyboardPolicy)
        #expect(engine.handle(type: systemGesture, event: event) != nil)
        lease.finish()
        engine.setCalibrationInputPolicy(nil)
    }

    @Test("A custom click owner consumes both mouse phases before fixed mappings")
    func customClickOwnerPrecedesFixedMappings() {
        let phases = ClickPhaseRecorder()
        var settings = GestureSettings.default
        settings.screenshot = .init(isEnabled: true, trigger: .fourFingerClick)
        let engine = KeyboardEngine(
            syntheticMarker: 982,
            onMatch: { _ in phases.recordMapping() },
            onStatus: { _ in },
            onGestureClick: { _, _ in
                phases.recordNormalClick()
                return true
            }
        )
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))
        engine.setGestureContactCount(4)
        guard
            let down = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDown,
                mouseCursorPosition: .zero,
                mouseButton: .left
            ),
            let up = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseUp,
                mouseCursorPosition: .zero,
                mouseButton: .left
            )
        else {
            Issue.record("Could not create mouse events")
            return
        }

        #expect(engine.handle(type: .leftMouseDown, event: down) == nil)
        #expect(engine.handle(type: .leftMouseUp, event: up) == nil)
        #expect(phases.normalClickCount == 2)
        #expect(phases.mappingCount == 0)
    }

    @Test("Capture hard-stops at its frame budget and reports an explicit overflow")
    func boundedCapture() throws {
        let sessionID = UUID()
        let tap = try trial(kind: .tap)
        let capture = GestureCalibrationCapture(sessionID: sessionID, trial: tap)
        let samples = touchSamples(count: 4, x: 0.5, y: 0.5)

        for index in 0...GestureCalibrationMeasurement.maximumFrameCount {
            _ = capture.receive(samples: samples, timestamp: Double(index) * 0.01)
        }
        let measurement = try capture.measurement()

        // The last slot stays reserved for the release frame (CA-5).
        #expect(measurement.frames.count == GestureCalibrationMeasurement.maximumFrameCount - 1)
        #expect(measurement.overflowed)
        #expect(!measurement.timedOut)
        #expect(capture.didReachCapacity)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .retry(.captureOverflow))
    }

    @Test("A delayed click callback cannot enter the next trial in the same session")
    func staleClickTrial() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let tap = try trial(kind: .tap)
        let lease = try router.acquireCalibration(sessionID: sessionID, trial: tap) { _ in }
        let monitor = GestureMonitor(inputRouter: router)
        try monitor.beginCalibrationTrial(sessionID: sessionID, trial: tap)
        let staleDown = GestureCalibrationClickEvent(
            sessionID: sessionID,
            trialID: tap.id,
            phase: .down,
            fingerCount: 4
        )
        #expect(monitor.handleCalibrationPhysicalClick(staleDown))

        let click = try trial(kind: .physicalClick)
        #expect(lease.update(trial: click))
        try monitor.beginCalibrationTrial(sessionID: sessionID, trial: click)
        let staleUp = GestureCalibrationClickEvent(
            sessionID: sessionID,
            trialID: tap.id,
            phase: .up,
            fingerCount: 4
        )
        #expect(!monitor.handleCalibrationPhysicalClick(staleUp))

        let measurement = try monitor.calibrationMeasurement(sessionID: sessionID)
        #expect(measurement.physicalMouseDownCount == 0)
        #expect(measurement.physicalMouseUpCount == 0)
        lease.finish()
    }

    @Test("Duplicate touch identifiers cancel safely instead of trapping")
    func duplicateIdentifiers() {
        let duplicate = [
            TouchSample(identifier: 1, x: 0.4, y: 0.4),
            TouchSample(identifier: 1, x: 0.5, y: 0.4),
            TouchSample(identifier: 2, x: 0.6, y: 0.4),
        ]
        var recognizer = MultifingerGestureRecognizer()

        #expect(recognizer.process(points: duplicate, timestamp: 1).isEmpty)
        #expect(recognizer.process(points: touchSamples(count: 3), timestamp: 1.1).isEmpty)
        #expect(recognizer.process(points: [], timestamp: 1.2).isEmpty)
    }

    @Test("Calibration UI publication is capped at display-friendly frequency")
    func publicationThrottle() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let neutral = try trial(kind: .neutralContacts)
        let lease = try router.acquireCalibration(
            sessionID: sessionID,
            trial: neutral
        ) { _ in }
        let monitor = GestureMonitor(inputRouter: router)
        var publications = 0
        monitor.onCalibrationSnapshot = { _ in publications += 1 }
        try monitor.beginCalibrationTrial(sessionID: sessionID, trial: neutral)

        for index in 0..<120 {
            monitor.receive(
                frame(
                    timestamp: Double(index) / 120,
                    count: 4,
                    x: 0.5,
                    y: 0.5
                )
            )
        }
        monitor.receive(frame(timestamp: 1.0, count: 0, x: 0.5, y: 0.5))

        #expect(publications <= 32)
        #expect(publications >= 24)
        lease.finish()
    }

    @Test("Calibration contact feedback renders at the production panel size")
    func contactFeedbackRendering() {
        let renderer = ImageRenderer(
            content: CalibrationContactView(
                expectedCount: 4,
                detectedCount: 3,
                phase: .vertical
            )
            .frame(width: 520, height: 220)
        )

        #expect(renderer.cgImage != nil)
    }

    @Test("The standard plan covers baseline and gesture calibration in twenty-two bounded trials")
    func standardTrialPlan() throws {
        let plan = try GestureCalibrationTrialPlan.standard()

        // Two extra horizontal sweeps give each axis four activation samples (CA-3).
        #expect(plan.count == 22)
        #expect(Set(plan.map(\.kind)) == Set(GestureCalibrationTrialKind.allCases))
        #expect(
            plan.allSatisfy {
                GestureFrame.supportedContactCounts.contains($0.expectedFingerCount)
            }
        )
        #expect(
            plan.filter { $0.expectedFingerCount < 3 }.allSatisfy {
                $0.kind == .neutralContacts
            }
        )
        #expect(plan.allSatisfy { $0.maximumDuration <= 8 })
    }

    @Test("Quick calibration includes only enabled gesture families and required controls")
    func quickTrialPlan() throws {
        var settings = GestureSettings.default
        settings.volumeAdjustment = .init(isEnabled: true, trigger: .fiveFinger)
        settings.mute = .init(isEnabled: true, trigger: .fourFingerTap)
        settings.playPause = .init(isEnabled: true, trigger: .fiveFingerTap)
        settings.screenshot = .init(isEnabled: true, trigger: .threeFingerClick)
        settings.interactiveWindowSwitcherEnabled = true

        let plan = try GestureCalibrationTrialPlan.quick(settings: settings)

        #expect(plan.count < 20)
        #expect(Set(plan.map(\.kind)) == Set(GestureCalibrationTrialKind.allCases))
        #expect(plan.filter { $0.kind == .verticalSweep }.allSatisfy { $0.expectedFingerCount == 5 })
        #expect(plan.filter { $0.kind == .horizontalSweep }.allSatisfy { $0.expectedFingerCount == 4 })
        #expect(plan.contains { $0.kind == .tap && $0.expectedFingerCount == 4 })
        #expect(plan.contains { $0.kind == .tap && $0.expectedFingerCount == 5 })
        #expect(plan.contains { $0.kind == .physicalClick && $0.expectedFingerCount == 3 })

        let minimal = try GestureCalibrationTrialPlan.quick(settings: .default)
        #expect(Set(minimal.map(\.kind)) == [.neutralContacts, .stillnessRejection])
    }

    @Test("Calibration mode handoff and minimum window rendering are stable")
    func calibrationModeHandoff() {
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        let launch = GestureCalibrationLaunchContext()
        #expect(launch.selection == .quick)
        #expect(launch.requestedMode == .quick)
        let firstRequestID = launch.requestID

        launch.selection = .full
        #expect(launch.requestedMode == .quick)
        #expect(launch.requestID == firstRequestID)
        launch.prepareLaunch()
        #expect(launch.requestedMode == .full)
        #expect(launch.requestID != firstRequestID)

        let calibration = GestureCalibrationModel(appModel: appModel, mode: launch.requestedMode)
        #expect(calibration.mode == .full)

        let view = GestureCalibrationWindow(appModel: appModel, mode: launch.requestedMode)
            .frame(width: 680, height: 520)
        #expect(ImageRenderer(content: view).cgImage != nil)
    }

    @Test("Changing calibrated thresholds cancels an in-flight lifecycle before replacement")
    func thresholdReplacementIsLifecycleSafe() {
        let monitor = GestureMonitor()
        var events: [GestureRecognitionEvent] = []
        monitor.onHorizontalGesture = { events.append($0) }
        monitor.receive(frame(timestamp: 0, count: 4, x: 0.4, y: 0.4))
        monitor.receive(frame(timestamp: 0.05, count: 4, x: 0.42, y: 0.4))
        #expect(events.contains { if case .horizontalBegan = $0 { true } else { false } })

        monitor.updateRecognitionThresholds(
            GestureRecognitionThresholds(horizontalActivationDistance: 0.012)
        )

        #expect(events.last == .horizontalCancelled)
    }

    private func trial(
        kind: GestureCalibrationTrialKind,
        direction: GestureCalibrationDirection? = nil
    ) throws -> GestureCalibrationTrial {
        try GestureCalibrationTrial(
            kind: kind,
            expectedFingerCount: 4,
            direction: direction
        )
    }

    private func frame(
        timestamp: TimeInterval,
        count: Int,
        x: CGFloat,
        y: CGFloat
    ) -> RawTouchFrame {
        RawTouchFrame(
            points: (0..<count).map { index in
                RawTouchPoint(
                    identifier: Int32(index + 1),
                    state: 4,
                    x: x + CGFloat(index) * 0.02,
                    y: y,
                    size: 1
                )
            },
            timestamp: timestamp
        )
    }

    private func touchSamples(
        count: Int,
        x: Double = 0.5,
        y: Double = 0.5
    ) -> [TouchSample] {
        (0..<count).map { index in
            TouchSample(
                identifier: Int32(index + 1),
                x: x + Double(index) * 0.02,
                y: y
            )
        }
    }
}

private final class FinishRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID] = []

    var sessionIDs: [UUID] { lock.withLock { values } }

    func record(_ sessionID: UUID) {
        lock.withLock { values.append(sessionID) }
    }
}

private final class ClickPhaseRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var phases: [ClickPhaseValue] = []
    private var normalClicks = 0
    private var mappings = 0

    var values: [ClickPhaseValue] { lock.withLock { phases } }
    var normalClickCount: Int { lock.withLock { normalClicks } }
    var mappingCount: Int { lock.withLock { mappings } }

    func record(_ phase: GestureCalibrationClickPhase, fingerCount: Int) {
        lock.withLock {
            phases.append(ClickPhaseValue(phase: phase, fingerCount: fingerCount))
        }
    }

    func recordNormalClick() {
        lock.withLock { normalClicks += 1 }
    }

    func recordMapping() {
        lock.withLock { mappings += 1 }
    }
}

private struct ClickPhaseValue: Equatable, Sendable {
    let phase: GestureCalibrationClickPhase
    let fingerCount: Int
}

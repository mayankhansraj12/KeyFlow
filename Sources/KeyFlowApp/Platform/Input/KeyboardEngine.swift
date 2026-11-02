import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore

enum KeyboardEngineStatus: Equatable, Sendable {
    case stopped
    case starting
    case running
    case permissionRequired(String)
    case failed(String)
}

final class KeyboardEngine: @unchecked Sendable {
    private static let systemGestureEventTypes: Set<UInt32> = [18, 19, 20, 29, 30, 31, 32]

    private let lock = NSLock()
    private var snapshot = RuntimeSnapshot(configuration: .init())
    private var paused = false
    private var contactLatch = GestureContactLatch()
    private var customGestureSuppressionFingerCount: Int?
    private var suppressedMouseUps = MouseUpSuppressionTable()
    private var clickRedelivery = ConsumedClickRedelivery()
    private var consumedKeyCodes: Set<UInt16> = []
    private var systemGestureLatch = SystemGestureSuppressionLatch()
    private var calibrationInputPolicy: GestureCalibrationKeyboardPolicy?
    private var eventTap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var thread: Thread?
    private var runGeneration: UInt64 = 0

    private let executionQueue = DispatchQueue(label: "app.keyflow.action-dispatch", qos: .userInteractive)
    private let syntheticMarker: Int64
    private let onMatch: @Sendable (Mapping) -> Void
    private let onStatus: @Sendable (KeyboardEngineStatus) -> Void
    private let onGestureClick: @Sendable (Int, GesturePhysicalClickPhase) -> Bool
    private let onCalibrationClick: @Sendable (GestureCalibrationClickEvent) -> Bool
    private let allowsFixedClickMappings: @Sendable () -> Bool
    private let replayClick: @Sendable (RedeliverableClick) -> Void
    private let pointerLocation: @Sendable () -> CGPoint?

    /// The click callbacks run on the event-tap thread and must return without
    /// blocking: every mouse event system-wide waits for them.
    /// `allowsFixedClickMappings` is false while an exclusive tool owns input.
    /// `replayClick` (default: post marker-stamped events) and `pointerLocation`
    /// serve `redeliverRejectedGestureClick`.
    init(
        syntheticMarker: Int64,
        onMatch: @escaping @Sendable (Mapping) -> Void,
        onStatus: @escaping @Sendable (KeyboardEngineStatus) -> Void,
        onGestureClick: @escaping @Sendable (Int, GesturePhysicalClickPhase) -> Bool,
        onCalibrationClick: @escaping @Sendable (GestureCalibrationClickEvent) -> Bool = {
            _ in false
        },
        allowsFixedClickMappings: @escaping @Sendable () -> Bool = { true },
        replayClick: (@Sendable (RedeliverableClick) -> Void)? = nil,
        pointerLocation: @escaping @Sendable () -> CGPoint? = { CGEvent(source: nil)?.location }
    ) {
        self.syntheticMarker = syntheticMarker
        self.replayClick = replayClick ?? { SyntheticClickReplay.post($0, marker: syntheticMarker) }
        self.pointerLocation = pointerLocation
        self.onMatch = onMatch
        self.onStatus = onStatus
        self.onGestureClick = onGestureClick
        self.onCalibrationClick = onCalibrationClick
        self.allowsFixedClickMappings = allowsFixedClickMappings
    }

    func update(snapshot: RuntimeSnapshot) {
        lock.withLock { self.snapshot = snapshot }
    }

    func setPaused(_ paused: Bool) {
        lock.withLock {
            self.paused = paused
            if paused {
                clearTransientSuppression()
                customGestureSuppressionFingerCount = nil
            }
        }
    }

    /// Classifies clicks and system gestures as if exactly `count` contacts
    /// had landed.
    func setGestureContactCount(_ count: Int) {
        setGestureContactLatch(GestureContactLatch(contactCount: count))
    }

    func setGestureContactLatch(_ latch: GestureContactLatch) {
        lock.withLock { contactLatch = latch }
    }

    func setCustomGestureSuppression(fingerCount: Int?) {
        lock.withLock {
            customGestureSuppressionFingerCount = fingerCount.flatMap {
                GestureFrame.supportedContactCounts.contains($0) ? $0 : nil
            }
        }
    }

    func setCalibrationInputPolicy(_ policy: GestureCalibrationKeyboardPolicy?) {
        lock.withLock {
            calibrationInputPolicy = policy
            systemGestureLatch.reset()
            clickRedelivery.invalidate()
            if policy == nil { suppressedMouseUps.removeCalibrationPairings() }
        }
    }

    func start() {
        let worker = lock.withLock { () -> Thread? in
            guard thread == nil else { return nil }
            runGeneration &+= 1
            let generation = runGeneration
            let worker = Thread { [weak self] in
                self?.runEventLoop(generation: generation)
            }
            worker.name = "KeyFlow Keyboard Event Tap"
            worker.qualityOfService = .userInteractive
            thread = worker
            return worker
        }
        guard let worker else { return }
        onStatus(.starting)
        worker.start()
    }

    /// Re-enables a tap macOS disabled. False only when the tap stays disabled, for
    /// example after a permission it needs was revoked, so it must be recreated.
    func reenableEventTapIfNeeded() -> Bool {
        guard let tap = lock.withLock({ eventTap }) else { return true }
        if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    /// Safe at any point of start-up: a worker that has not published its run
    /// loop yet sees the new generation and never runs its tap.
    func stop() {
        let loop = lock.withLock { () -> CFRunLoop? in
            runGeneration &+= 1
            let current = runLoop
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
            eventTap = nil
            runLoop = nil
            thread = nil
            clearTransientSuppression()
            return current
        }
        if let loop { CFRunLoopStop(loop) }
        onStatus(.stopped)
    }

    private func runEventLoop(generation: UInt64) {
        let mask = Self.systemGestureEventTypes.reduce(
            CGEventMask(1 << CGEventType.keyDown.rawValue)
                | CGEventMask(1 << CGEventType.keyUp.rawValue)
                | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
                | CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
                | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
                | CGEventMask(1 << CGEventType.rightMouseUp.rawValue)
        ) { partial, eventType in
            partial | CGEventMask(1 << eventType)
        }
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: keyFlowEventTapCallback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            )
        else {
            let isCurrent = lock.withLock { () -> Bool in
                guard runGeneration == generation else { return false }
                thread = nil
                return true
            }
            guard isCurrent else { return }
            onStatus(
                EventTapFailureDiagnosis.status(
                    accessibilityTrusted: AXIsProcessTrusted(),
                    postEventGranted: CGPreflightPostEventAccess(),
                    listenEventGranted: CGPreflightListenEventAccess()
                )
            )
            return
        }

        let currentLoop = CFRunLoopGetCurrent()
        let isCurrent = lock.withLock { () -> Bool in
            guard runGeneration == generation else { return false }
            eventTap = tap
            runLoop = currentLoop
            return true
        }
        guard isCurrent else {
            CFMachPortInvalidate(tap)
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(currentLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        if lock.withLock({ runGeneration == generation }) { onStatus(.running) }
        // Bounded waits re-check the generation, so even a stop that lands
        // before this loop starts running ends it within a second.
        while lock.withLock({ runGeneration == generation }) {
            let result = CFRunLoopRunInMode(.defaultMode, 1, false)
            if result == .finished || result == .stopped { break }
        }
        CFRunLoopRemoveSource(currentLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        lock.withLock {
            // A restart may already have installed the next tap.
            if eventTap === tap { eventTap = nil }
            if runLoop === currentLoop { runLoop = nil }
        }
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passThrough = Unmanaged.passUnretained(event)
        let now = ProcessInfo.processInfo.systemUptime
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Events were missed while the tap was off; no pairing or held
            // chord recorded before that can be trusted to see its release.
            let tap = lock.withLock { () -> CFMachPort? in
                clearTransientSuppression()
                return eventTap
            }
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return passThrough
        }

        if type == .leftMouseUp || type == .rightMouseUp {
            return handleMouseUp(type: type, event: event, timestamp: now)
        }
        if type == .keyUp {
            guard event.getIntegerValueField(.eventSourceUserData) != syntheticMarker else {
                return passThrough
            }
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let wasConsumed = lock.withLock { consumedKeyCodes.remove(keyCode) != nil }
            return wasConsumed ? nil : passThrough
        }

        if Self.systemGestureEventTypes.contains(type.rawValue) {
            return suppressesSystemGesture(type: type, timestamp: now) ? nil : passThrough
        }

        let state = lock.withLock {
            (
                snapshot: snapshot,
                paused: paused,
                fingerCount: contactLatch.effectiveFingerCount(at: now),
                calibrationPolicy: calibrationInputPolicy
            )
        }

        guard event.getIntegerValueField(.eventSourceUserData) != syntheticMarker else {
            return passThrough
        }

        guard !state.paused else { return passThrough }

        if type == .leftMouseDown || type == .rightMouseDown {
            let button: TapMouseButton = type == .leftMouseDown ? .left : .right
            let eventNumber = event.getIntegerValueField(.mouseEventNumber)
            lock.withLock {
                suppressedMouseUps.discard(button: button)
                clickRedelivery.invalidate()
            }
            let decision = clickOwner(
                fingerCount: state.fingerCount,
                snapshot: state.snapshot,
                calibrationPolicy: state.calibrationPolicy
            )
            guard let decision else { return passThrough }
            let click = RedeliverableClick(
                button: button,
                eventNumber: eventNumber,
                location: event.location,
                clickState: event.getIntegerValueField(.mouseEventClickState),
                flags: event.flags.rawValue,
                downTime: now
            )
            lock.withLock {
                suppressedMouseUps.suppress(
                    button: button, eventNumber: eventNumber, timestamp: now, owner: decision.owner)
                if decision.isPrediction { clickRedelivery.consumed(click) }
            }
            return nil
        }

        guard type == .keyDown else { return passThrough }
        lock.withLock { clickRedelivery.invalidate() }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            // Autorepeat never fires a mapping again; a consumed chord stays
            // swallowed for as long as its key is held.
            let isHeld = lock.withLock { consumedKeyCodes.contains(keyCode) }
            return isHeld ? nil : passThrough
        }
        let modifiers = ModifierKeys(cgEventFlags: event.flags)
        guard let mapping = state.snapshot.matchKeyboard(keyCode: keyCode, modifiers: modifiers)
        else {
            lock.withLock { _ = consumedKeyCodes.remove(keyCode) }
            return passThrough
        }

        executionQueue.async { [onMatch] in onMatch(mapping) }
        guard mapping.consumesKeyboardInput else {
            lock.withLock { _ = consumedKeyCodes.remove(keyCode) }
            return passThrough
        }
        lock.withLock { _ = consumedKeyCodes.insert(keyCode) }
        return nil
    }

    /// The custom candidate the most recent consumed gesture click went to
    /// failed without any action: hand the click back when that is still safe
    /// (see `ConsumedClickRedelivery`).
    func redeliverRejectedGestureClick() {
        let pointer = pointerLocation()
        let now = ProcessInfo.processInfo.systemUptime
        guard let replay = lock.withLock({ clickRedelivery.reject(time: now, pointer: pointer) }) else { return }
        replayClick(replay)
    }

    /// Decides who consumes a mouse-down, in priority order: an active
    /// calibration trial, a gesture owner reported by `onGestureClick` (a
    /// prediction that may be handed back), then a fixed click mapping. Returns
    /// nil when the native click passes through.
    private func clickOwner(
        fingerCount: Int,
        snapshot: RuntimeSnapshot,
        calibrationPolicy: GestureCalibrationKeyboardPolicy?
    ) -> (owner: SuppressedClickOwner, isPrediction: Bool)? {
        if let policy = calibrationPolicy {
            guard fingerCount == policy.expectedFingerCount else { return nil }
            let click = GestureCalibrationClickEvent(
                sessionID: policy.sessionID,
                trialID: policy.trialID,
                phase: .down,
                fingerCount: fingerCount
            )
            return onCalibrationClick(click) ? (.calibration(click), false) : nil
        }
        guard GestureFrame.supportedContactCounts.contains(fingerCount) else { return nil }
        if onGestureClick(fingerCount, .down) {
            return (.gesture(fingerCount: fingerCount), true)
        }
        guard allowsFixedClickMappings(),
            let clickTrigger = TriggerKind.physicalClick(fingerCount: fingerCount),
            let mapping = snapshot.matchGesture(clickTrigger)
        else { return nil }
        executionQueue.async { [onMatch] in onMatch(mapping) }
        return (.gesture(fingerCount: fingerCount), false)
    }

    private func handleMouseUp(
        type: CGEventType,
        event: CGEvent,
        timestamp: TimeInterval
    ) -> Unmanaged<CGEvent>? {
        let button: TapMouseButton = type == .leftMouseUp ? .left : .right
        let eventNumber = event.getIntegerValueField(.mouseEventNumber)
        let owner = lock.withLock {
            suppressedMouseUps.takeOwner(
                button: button,
                eventNumber: eventNumber,
                timestamp: timestamp
            )
        }
        switch owner {
        case let .calibration(click):
            _ = onCalibrationClick(
                GestureCalibrationClickEvent(
                    sessionID: click.sessionID,
                    trialID: click.trialID,
                    phase: .up,
                    fingerCount: click.fingerCount
                )
            )
            return nil
        case let .gesture(fingerCount):
            _ = onGestureClick(fingerCount, .up)
            let replay = lock.withLock {
                clickRedelivery.mouseUp(
                    button: button, eventNumber: eventNumber, location: event.location, time: timestamp)
            }
            if let replay { replayClick(replay) }
            return nil
        case nil:
            return Unmanaged.passUnretained(event)
        }
    }

    private func suppressesSystemGesture(type: CGEventType, timestamp: TimeInterval) -> Bool {
        lock.withLock {
            guard !paused else {
                systemGestureLatch.reset()
                return false
            }
            let fingerCount = contactLatch.effectiveFingerCount(at: timestamp)
            let policy = calibrationInputPolicy
            let snapshot = snapshot
            let lifecycleDecision = systemGestureLatch.shouldSuppress(
                eventType: type.rawValue,
                fingerCount: fingerCount,
                timestamp: timestamp
            ) { count in
                if let policy {
                    return count == policy.expectedFingerCount && policy.suppressesSystemGestures
                }
                return count > 0 && snapshot.suppressesSystemGestures(fingerCount: count)
            }
            guard policy == nil else { return lifecycleDecision }
            // Custom late suppression is documented to begin at commitment.
            let customSuppression =
                customGestureSuppressionFingerCount != nil
                && customGestureSuppressionFingerCount == fingerCount
            return lifecycleDecision || customSuppression
        }
    }

    /// Must be called with `lock` held.
    private func clearTransientSuppression() {
        suppressedMouseUps.removeAll()
        clickRedelivery.invalidate()
        consumedKeyCodes.removeAll()
        systemGestureLatch.reset()
    }
}

private let keyFlowEventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let engine = Unmanaged<KeyboardEngine>.fromOpaque(userInfo).takeUnretainedValue()
    return engine.handle(type: type, event: event)
}

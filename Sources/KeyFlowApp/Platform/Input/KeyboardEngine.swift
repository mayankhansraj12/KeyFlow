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
    static let systemGestureEventTypes: Set<UInt32> = [18, 19, 20, 29, 30, 31, 32]

    let lock = NSLock()
    var snapshot = RuntimeSnapshot(configuration: .init())
    private(set) var paused = false
    private var contactLatch = GestureContactLatch()
    private var customGestureSuppressionFingerCount: Int?
    private var suppressedMouseUps = MouseUpSuppressionTable()
    private var clickRedelivery = ConsumedClickRedelivery()
    var keyboardTrigger = KeyboardTriggerEngine()
    private var onEmergencyPause: (@Sendable () -> Void)?
    /// Whether Caps Lock (or the F18 it is mapped to) is physically down.
    private let hyperKeyIsDown: @Sendable () -> Bool
    private let postHyperTap: @Sendable () -> Void
    let modifierTapVeto: ModifierTapVeto
    /// Presses the keys of a held repeat-while-held shortcut once more. The
    /// first press goes through `onMatch` like any other shortcut.
    private let postRepeat: @Sendable (KeyStroke) -> Void
    /// The frontmost app, as given by the frontmost-application monitor.
    private var frontmostBundleIdentifier: String?
    private(set) var frontmostApplication = ApplicationContextTable.unknown
    private(set) var suspendedHere = false
    private var tapResets = 0
    private var systemGestureLatch = SystemGestureSuppressionLatch()
    private var calibrationInputPolicy: GestureCalibrationKeyboardPolicy?
    let installTap: EventTapInstaller
    var eventTap: (any InstalledEventTap)?
    /// What `eventTap` observes beyond the events KeyFlow always needs.
    var tapInterest: EventInterest = []
    var runLoop: CFRunLoop?
    var thread: Thread?
    var runGeneration: UInt64 = 0

    let executionQueue = DispatchQueue(label: "app.keyflow.action-dispatch", qos: .userInteractive)
    private let syntheticMarker: Int64
    let onMatch: @Sendable (Mapping) -> Void
    let onStatus: @Sendable (KeyboardEngineStatus) -> Void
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
        pointerLocation: @escaping @Sendable () -> CGPoint? = { CGEvent(source: nil)?.location },
        hyperKeyIsDown: @escaping @Sendable () -> Bool = KeyboardEngine.physicalHyperKeyIsDown,
        postHyperTap: (@Sendable () -> Void)? = nil,
        modifierTapVeto: ModifierTapVeto = .system,
        postRepeat: (@Sendable (KeyStroke) -> Void)? = nil,
        installTap: @escaping EventTapInstaller = SystemEventTap.install
    ) {
        self.syntheticMarker = syntheticMarker
        self.hyperKeyIsDown = hyperKeyIsDown
        self.modifierTapVeto = modifierTapVeto
        self.postRepeat = postRepeat ?? { SystemKeystrokePoster.post($0, marker: syntheticMarker) }
        self.installTap = installTap
        self.postHyperTap = postHyperTap ?? { KeyboardEngine.postEscape(marker: syntheticMarker) }
        self.replayClick = replayClick ?? { SyntheticClickReplay.post($0, marker: syntheticMarker) }
        self.pointerLocation = pointerLocation
        self.onMatch = onMatch
        self.onStatus = onStatus
        self.onGestureClick = onGestureClick
        self.onCalibrationClick = onCalibrationClick
        self.allowsFixedClickMappings = allowsFixedClickMappings
    }

    func update(snapshot: RuntimeSnapshot) {
        lock.withLock {
            self.snapshot = snapshot
            keyboardTrigger.emergencyPauseEnabled = snapshot.emergencyPauseEnabled
            keyboardTrigger.hyperKey = snapshot.hyperKey
            keyboardTrigger.abortPendingRecognition()
            resolveFrontmostApplication()
        }
        refreshTapInterest()
    }

    /// Records the frontmost app and returns whether KeyFlow is suspended in
    /// it. Called on the main thread, never from the tap callback.
    @discardableResult
    func setFrontmostApplication(_ bundleIdentifier: String?) -> Bool {
        lock.withLock {
            if bundleIdentifier != frontmostBundleIdentifier { keyboardTrigger.endGesturesForApplicationSwitch() }
            frontmostBundleIdentifier = bundleIdentifier
            resolveFrontmostApplication()
            return suspendedHere
        }
    }

    /// Whether KeyFlow behaves as paused because the frontmost app is suspended.
    var isSuspendedHere: Bool { lock.withLock { suspendedHere } }

    /// Must be called with `lock` held.
    private func resolveFrontmostApplication() {
        let index = snapshot.applications.index(of: frontmostBundleIdentifier)
        let suspended = snapshot.applications.isSuspended(index)
        if index != frontmostApplication {
            // A consumed key's release is still swallowed after the switch.
            keyboardTrigger.abortPendingRecognition()
        }
        if suspended, !suspendedHere {
            clearTransientSuppression()
        }
        frontmostApplication = index
        suspendedHere = suspended
    }

    /// Times macOS disabled the tap this session (timeouts or user input).
    var tapResetCount: Int { lock.withLock { tapResets } }

    /// Called on the action queue when five Escapes ask KeyFlow to pause.
    func setEmergencyPauseHandler(_ handler: (@Sendable () -> Void)?) {
        lock.withLock { onEmergencyPause = handler }
    }

    /// Forgets swallowed keys, click pairings, and system-gesture decisions.
    /// Afterwards a release whose press was swallowed reaches the app.
    func resetTransientState() {
        lock.withLock { clearTransientSuppression() }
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

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passThrough = Unmanaged.passUnretained(event)
        let now = ProcessInfo.processInfo.systemUptime
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Events were missed while the tap was off; no pairing or held
            // chord recorded before that can be trusted to see its release.
            let tap = lock.withLock { () -> (any InstalledEventTap)? in
                tapResets += 1
                clearTransientSuppression()
                return eventTap
            }
            tap?.setEnabled(true)
            return passThrough
        }

        // Events KeyFlow posts itself pass before any pairing or matching, so a
        // replayed mouse-up can never take the pairing of a real click.
        guard event.getIntegerValueField(.eventSourceUserData) != syntheticMarker else {
            return passThrough
        }

        if type == .flagsChanged {
            observeModifierChange(event, now: now)
            return passThrough
        }
        if Self.interruptsModifierTap(type) { lock.withLock { keyboardTrigger.interruptModifierTap() } }

        if type == .leftMouseUp || type == .rightMouseUp {
            return handleMouseUp(type: type, event: event, timestamp: now)
        }
        if type == .keyUp {
            let input = KeyInputEvent(
                phase: .up,
                keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
                timestamp: now
            )
            let decision = lock.withLock {
                keyboardTrigger.handle(input, index: snapshot.keyboardIndex, mappings: [], isPaused: paused)
            }
            if decision.signal == .hyperTap {
                executionQueue.async { [postHyperTap] in postHyperTap() }
            }
            return decision.disposition == .swallow ? nil : passThrough
        }

        if Self.systemGestureEventTypes.contains(type.rawValue) {
            return suppressesSystemGesture(type: type, timestamp: now) ? nil : passThrough
        }

        let state = lock.withLock {
            (
                snapshot: snapshot,
                paused: paused || suspendedHere,
                fingerCount: contactLatch.effectiveFingerCount(at: now),
                calibrationPolicy: calibrationInputPolicy
            )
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
        let input = KeyInputEvent(
            phase: .down,
            keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
            modifiers: ModifierKeys(cgEventFlags: event.flags),
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            timestamp: now
        )
        // Never trust a held Hyper the hardware disagrees with: a missed F18
        // release must not swallow every later key.
        if input.keyCode != HyperKeySettings.keyCode, lock.withLock({ keyboardTrigger.isHyperHeld }),
            !hyperKeyIsDown()
        {
            lock.withLock { keyboardTrigger.releaseHyper() }
        }
        // Rule indices are read against the same snapshot they came from.
        let (decision, fired, repeated) = lock.withLock { () -> (KeyInputDecision, Mapping?, KeyStroke?) in
            clickRedelivery.invalidate()
            let decision = keyboardTrigger.handle(
                input,
                index: snapshot.keyboardIndex,
                mappings: snapshot.keyboardMappings,
                isPaused: paused || suspendedHere,
                application: frontmostApplication
            )
            return (
                decision, decision.firedRuleIndex.map { snapshot.keyboardMappings[Int($0)] },
                decision.repeatedRuleIndex.flatMap { snapshot.keyboardMappings[Int($0)].action.keyStroke }
            )
        }
        if decision.signal == .emergencyPause, let handler = lock.withLock({ onEmergencyPause }) {
            executionQueue.async { handler() }
        }
        if let fired { executionQueue.async { [onMatch] in onMatch(fired) } }
        if let repeated { executionQueue.async { [postRepeat] in postRepeat(repeated) } }
        return decision.disposition == .swallow ? nil : passThrough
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
            guard !paused, !suspendedHere else {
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
    func clearTransientSuppression() {
        suppressedMouseUps.removeAll()
        clickRedelivery.invalidate()
        keyboardTrigger.resetTransientState()
        systemGestureLatch.reset()
    }
}

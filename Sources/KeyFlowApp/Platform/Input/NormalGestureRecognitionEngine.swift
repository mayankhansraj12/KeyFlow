import Foundation
import KeyFlowCore

/// Owns normal-route recognition away from the main actor. The raw provider is
/// serial, but the mailbox still coalesces replaceable movement if UI or action
/// work temporarily delays delivery. Count changes and final release are never
/// intentionally coalesced.
final class NormalGestureRecognitionEngine: @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "app.keyflow.gesture-recognition",
        qos: .userInteractive
    )
    private let mailboxLock = NSLock()
    private let clickGate: GesturePhysicalClickGate?
    private let onResult: @Sendable (NormalGestureRecognitionResult) -> Void
    private var mailbox = NormalGestureFrameMailbox()
    private var drainScheduled = false
    private var receivedFrameCount: UInt64 = 0
    private var coalescedFrameCount: UInt64 = 0
    private var overflowCount: UInt64 = 0
    private var mailboxHighWaterMark = 0

    // Accessed only on `queue`.
    private var generation: UInt64 = 0
    private var recognizer = GestureEngineCompatibilityAdapter()
    private var customRecognizer = CustomGestureRuntimeEngine()
    private var fixedGestureContactCounts: Set<Int> = [3, 4, 5]
    private var fixedConsumers = FixedGestureConsumers(triggers: [])
    private var continuousConsumers = ContinuousGestureConsumers.all
    private var lifecycle = NormalGestureLifecycle()
    private var volumePreferences = VolumeAdjustmentPreferences.default
    private var isPaused = false
    private var isLockedUntilRelease = false
    /// Whether contacts were down at the newest processed frame; nil when no
    /// frame was processed since a route change, where the caller knows best.
    private var contactsDown: Bool?
    private var lastContactCount = 0
    private var lastFrameTimestamp: TimeInterval?
    private var framesSinceReset: UInt64 = 0
    private var processedFrameCount: UInt64 = 0
    private var irrelevantFrameCount: UInt64 = 0
    private var publishedResultCount: UInt64 = 0
    private var publication = NormalGestureResultPublication()

    init(
        mailboxCapacity: Int = 8,
        clickGate: GesturePhysicalClickGate? = nil,
        onResult: @escaping @Sendable (NormalGestureRecognitionResult) -> Void
    ) {
        self.clickGate = clickGate
        self.onResult = onResult
        mailbox = NormalGestureFrameMailbox(capacity: mailboxCapacity)
    }

    /// Used at route changes, where only the caller saw the contacts.
    @discardableResult
    func reset(lockUntilRelease: Bool = false) -> UInt64 {
        queue.sync {
            advanceGeneration()
            recognizer.reset()
            customRecognizer.reset()
            lifecycle.end()
            isLockedUntilRelease = lockUntilRelease || discardPendingFrames() == true
            contactsDown = nil
            framesSinceReset = 0
            publication = NormalGestureResultPublication()
            publishClickOwner()
            return generation
        }
    }

    @discardableResult
    func setPaused(_ paused: Bool, lockUntilRelease: Bool) -> UInt64 {
        queue.sync {
            advanceGeneration()
            isPaused = paused
            recognizer.reset()
            customRecognizer.reset()
            lifecycle.end()
            isLockedUntilRelease = contactsRemainDown(callerView: lockUntilRelease)
            publication = NormalGestureResultPublication(contactCount: paused ? 0 : -1)
            publishClickOwner()
            return generation
        }
    }

    func updateSnapshot(
        _ snapshot: CompiledGestureSnapshot,
        fixedGestureContactCounts: Set<Int>,
        fixedGestureTriggers: Set<TriggerKind> = [],
        continuousConsumers: ContinuousGestureConsumers = .all,
        lockUntilRelease: Bool,
        contactCount: Int
    ) -> NormalGestureRecognitionResult {
        queue.sync {
            advanceGeneration()
            let customUpdate = customRecognizer.replaceSnapshot(snapshot)
            let fixedEvent = recognizer.cancel()
            self.continuousConsumers = continuousConsumers
            recognizer.setContinuousConsumers(continuousConsumers)
            self.fixedGestureContactCounts = fixedGestureContactCounts
            fixedConsumers = FixedGestureConsumers(triggers: fixedGestureTriggers)
            lifecycle.end()
            isLockedUntilRelease = contactsRemainDown(callerView: lockUntilRelease)
            publication = NormalGestureResultPublication()
            publishClickOwner()
            return result(
                contactCount: contactCount, customUpdate: customUpdate, fixedEvents: fixedEvent.map { [$0] } ?? [])
        }
    }

    func updateThresholds(
        _ thresholds: GestureRecognitionThresholds,
        lockUntilRelease: Bool,
        contactCount: Int
    ) -> NormalGestureRecognitionResult {
        queue.sync {
            advanceGeneration()
            let customUpdate = customRecognizer.cancel()
            let fixedEvent = recognizer.cancel()
            recognizer = GestureEngineCompatibilityAdapter(thresholds: thresholds)
            recognizer.setContinuousConsumers(continuousConsumers)
            lifecycle.end()
            isLockedUntilRelease = contactsRemainDown(callerView: lockUntilRelease)
            publication = NormalGestureResultPublication()
            publishClickOwner()
            return result(
                contactCount: contactCount, customUpdate: customUpdate, fixedEvents: fixedEvent.map { [$0] } ?? [])
        }
    }

    func updateVolumePreferences(_ preferences: VolumeAdjustmentPreferences) {
        queue.sync { volumePreferences = preferences }
    }

    func updateSurfaceAspectRatio(_ aspectRatio: Double) {
        queue.sync { customRecognizer.surfaceAspectRatio = aspectRatio }
    }

    /// The geometry the next custom lifecycle starts with.
    var surfaceAspectRatio: Double {
        queue.sync { customRecognizer.surfaceAspectRatio }
    }

    func enqueue(_ frame: RawTouchFrame) {
        // Counted before the mailbox sees it, so the gate never treats an
        // unprocessed frame's click prediction as fresh.
        clickGate?.frameQueued(timestamp: frame.timestamp)
        let offer = mailboxLock.withLock { () -> (schedules: Bool, dropped: Int) in
            receivedFrameCount &+= 1
            let pending = mailbox.frames.count
            switch mailbox.offer(frame) {
            case .enqueued:
                break
            case .coalesced:
                coalescedFrameCount &+= 1
            case .overflowed:
                overflowCount &+= 1
            }
            mailboxHighWaterMark = max(mailboxHighWaterMark, mailbox.frames.count)
            let dropped = pending + 1 - mailbox.frames.count
            guard !drainScheduled else { return (false, dropped) }
            drainScheduled = true
            return (true, dropped)
        }
        clickGate?.queuedFramesDropped(offer.dropped)
        if offer.dropped > 0 { KeyFlowPerformance.event("FrameCoalesced", using: KeyFlowPerformance.input) }
        guard offer.schedules else { return }
        queue.async { [weak self] in self?.drainMailbox() }
    }

    func processSynchronously(_ frame: RawTouchFrame) -> NormalGestureRecognitionResult {
        clickGate?.observeFrame(timestamp: frame.timestamp)
        return queue.sync {
            let result = process(frame)
            publishClickOwner()
            return result
        }
    }

    func metricsSnapshot() -> NormalGestureRecognitionMetrics {
        queue.sync {
            let processed = processedFrameCount
            let irrelevant = irrelevantFrameCount
            let published = publishedResultCount
            return mailboxLock.withLock {
                NormalGestureRecognitionMetrics(
                    receivedFrames: receivedFrameCount,
                    coalescedFrames: coalescedFrameCount,
                    processedFrames: processed,
                    irrelevantFrames: irrelevant,
                    publishedResults: published,
                    overflowCount: overflowCount,
                    mailboxHighWaterMark: mailboxHighWaterMark
                )
            }
        }
    }

    /// Applies a click phase the event tap has already decided on. A click-down
    /// the system received ends custom recognition for this lifecycle, so no
    /// custom gesture can claim a click that also reached an application.
    func processPhysicalClick(
        fingerCount: Int,
        phase: GesturePhysicalClickPhase,
        timestamp: TimeInterval?,
        consumesNativeClick: Bool
    ) -> NormalGestureRecognitionResult {
        queue.sync {
            defer { publishClickOwner() }
            guard !isPaused, !isLockedUntilRelease else {
                return emptyResult(contactCount: lastContactCount)
            }
            let customUpdate =
                phase == .down && !consumesNativeClick
                ? customRecognizer.rejectPhysicalClick()
                : customRecognizer.processPhysicalClick(
                    fingerCount: fingerCount,
                    phase: phase,
                    timestamp: timestamp ?? lastFrameTimestamp ?? 0
                )
            if customUpdate?.arbitration.hasWinner == true {
                _ = lifecycle.claim(.custom)
            }
            let fixedEvent =
                phase == .down && lifecycle.isFixedActive
                ? recognizer.suppressUntilRelease()
                : nil
            return result(
                contactCount: lastContactCount, customUpdate: customUpdate, fixedEvents: fixedEvent.map { [$0] } ?? [])
        }
    }

    /// A release the exclusive route delivered after normal mode resumed. It
    /// still ends the release barrier, unless a newer normal frame arrived.
    func acknowledgeRouteRelease() -> Bool {
        queue.sync {
            guard framesSinceReset == 0,
                mailboxLock.withLock({ mailbox.frames.isEmpty })
            else { return false }
            isLockedUntilRelease = false
            contactsDown = false
            lastContactCount = 0
            publishClickOwner()
            return true
        }
    }

    func cancel() -> NormalGestureRecognitionResult {
        queue.sync {
            advanceGeneration()
            let customUpdate = customRecognizer.cancel()
            let fixedEvent = recognizer.cancel()
            lifecycle.end()
            _ = discardPendingFrames()
            publication = NormalGestureResultPublication(contactCount: 0)
            publishClickOwner()
            return result(contactCount: 0, customUpdate: customUpdate, fixedEvents: fixedEvent.map { [$0] } ?? [])
        }
    }

    private func drainMailbox() {
        while true {
            let next = mailboxLock.withLock { () -> (RawTouchFrame?, Bool) in
                guard !mailbox.frames.isEmpty else {
                    drainScheduled = false
                    return (nil, false)
                }
                let value = mailbox.takeNext()
                return (value.frame, value.overflowed)
            }
            guard let frame = next.0 else { return }
            let recognition = KeyFlowPerformance.begin("Recognition", using: KeyFlowPerformance.input)
            if next.1 {
                isLockedUntilRelease = true
                let customUpdate = customRecognizer.cancel()
                let fixedEvent = recognizer.cancel()
                lifecycle.end()
                publishIfNeeded(
                    result(
                        contactCount: frame.points.count, customUpdate: customUpdate,
                        fixedEvents: fixedEvent.map { [$0] } ?? [])
                )
            }
            publishIfNeeded(process(frame))
            publishClickOwner(processedQueuedFrames: 1)
            recognition.end()
        }
    }

    private func process(_ frame: RawTouchFrame) -> NormalGestureRecognitionResult {
        processedFrameCount &+= 1
        framesSinceReset &+= 1
        let points = frame.points
        contactsDown = !points.isEmpty
        lastContactCount = points.count
        lastFrameTimestamp = frame.timestamp
        if let aspectRatio = frame.surfaceAspectRatio, aspectRatio != customRecognizer.surfaceAspectRatio {
            // Frames carry the owning trackpad's geometry, so a lifecycle on another
            // trackpad starts with its own aspect ratio, in order with its frames.
            customRecognizer.surfaceAspectRatio = aspectRatio
        }
        if isPaused || isLockedUntilRelease {
            if points.isEmpty {
                isLockedUntilRelease = false
                lifecycle.end()
            }
            return emptyResult(contactCount: points.count)
        }

        var fixedEvents: [GestureRecognitionEvent] = []
        if lifecycle.isStale(given: points) {
            // The previous lifecycle never delivered its release. Cancel it
            // rather than let this unrelated touch end or activate it.
            if let cancellation = recognizer.cancel() { fixedEvents.append(cancellation) }
            lifecycle.end()
        }
        lifecycle.observe(points)
        let customRequiresFrame = customRecognizer.requiresFrame(contactCount: points.count)
        let fixedRequiresFrame =
            lifecycle.isFixedActive
            || (!points.isEmpty && fixedGestureContactCounts.contains(points.count))
        guard customRequiresFrame || fixedRequiresFrame else {
            irrelevantFrameCount &+= 1
            if points.isEmpty { lifecycle.end() }
            return result(contactCount: points.count, customUpdate: nil, fixedEvents: fixedEvents)
        }

        let samples = points.map {
            TouchSample(identifier: $0.identifier, x: Double($0.x), y: Double($0.y))
        }
        var customUpdate =
            customRequiresFrame
            ? customRecognizer.process(points: samples, timestamp: frame.timestamp)
            : nil
        if customUpdate?.arbitration.hasWinner == true {
            _ = lifecycle.claim(.custom)
        }
        if fixedRequiresFrame {
            let fixed = processFixed(samples: samples, timestamp: frame.timestamp)
            fixedEvents += fixed.events
            if fixed.claimedLifecycle, let cancellation = customRecognizer.suppressUntilRelease() {
                customUpdate = cancellation
            }
        }
        if points.isEmpty { lifecycle.end() }
        return result(contactCount: points.count, customUpdate: customUpdate, fixedEvents: fixedEvents)
    }

    /// Whoever wins first owns the physical gesture: after a custom win the
    /// fixed recognizer is suppressed until release, and an acting fixed
    /// event suppresses custom recognition until release.
    private func processFixed(
        samples: [TouchSample],
        timestamp: TimeInterval
    ) -> (events: [GestureRecognitionEvent], claimedLifecycle: Bool) {
        if !samples.isEmpty { lifecycle.beginFixed() }
        guard lifecycle.owner != .custom else {
            let cancellation =
                samples.isEmpty ? recognizer.cancel() : recognizer.suppressUntilRelease()
            return (cancellation.map { [$0] } ?? [], false)
        }
        let events = recognizer.process(
            points: samples,
            timestamp: timestamp,
            verticalResponseMilliseconds: volumePreferences.responseMilliseconds
        )
        let claimed =
            !samples.isEmpty
            && events.contains(where: fixedConsumers.acts(on:))
            && lifecycle.claim(.fixed)
        return (events, claimed)
    }

    private func emptyResult(contactCount: Int) -> NormalGestureRecognitionResult {
        result(contactCount: contactCount, customUpdate: nil, fixedEvents: [])
    }

    private func result(
        contactCount: Int,
        customUpdate: CustomGestureRuntimeUpdate?,
        fixedEvents: [GestureRecognitionEvent]
    ) -> NormalGestureRecognitionResult {
        NormalGestureRecognitionResult(
            generation: generation,
            contactCount: contactCount,
            customUpdate: customUpdate,
            fixedEvents: fixedEvents
        )
    }

    /// Returns whether contacts are down at the newest pending frame, or nil
    /// when nothing was pending. A pending release always survives.
    private func discardPendingFrames() -> Bool? {
        let discarded = mailboxLock.withLock { () -> (contactsDown: Bool?, dropped: Int) in
            let pending = mailbox.frames.count
            let contactsDown = mailbox.discardRetainingRelease()
            return (contactsDown, pending - mailbox.frames.count)
        }
        clickGate?.queuedFramesDropped(discarded.dropped)
        return discarded.contactsDown
    }

    /// Whether a generation bump must lock recognition until release. In
    /// normal mode this engine sees every frame first, so its own knowledge
    /// beats the main actor's, which can lag behind a release in flight.
    private func contactsRemainDown(callerView: Bool) -> Bool {
        discardPendingFrames() ?? contactsDown ?? callerView
    }

    /// Publishes, for the event-tap thread, the finger count whose click-down
    /// a live custom click candidate would accept now, whether a custom gesture
    /// already won this lifecycle, and how fresh that prediction is.
    private func publishClickOwner(processedQueuedFrames: Int = 0) {
        guard let clickGate else { return }
        let fingerCount =
            isPaused || isLockedUntilRelease
            ? nil : customRecognizer.physicalClickOwnerFingerCount()
        clickGate.publishNormalRecognition(
            clickOwner: fingerCount.map { .init(fingerCount: $0, isCommitted: lifecycle.owner == .custom) },
            processedFrameTimestamp: lastFrameTimestamp,
            processedQueuedFrames: processedQueuedFrames
        )
    }

    private func publishIfNeeded(_ result: NormalGestureRecognitionResult) {
        guard publication.shouldPublish(result) else { return }
        publishedResultCount &+= 1
        onResult(result)
    }

    private func advanceGeneration() {
        generation &+= 1
        if generation == 0 { generation = 1 }
    }
}

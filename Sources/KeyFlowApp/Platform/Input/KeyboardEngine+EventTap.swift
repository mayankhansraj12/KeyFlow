import ApplicationServices
import CoreGraphics
import Foundation

/// The event tap's lifecycle: a dedicated thread owns the tap and its run loop,
/// and a generation counter makes start and stop safe in any order.
extension KeyboardEngine {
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
        if !tap.isEnabled { tap.setEnabled(true) }
        let isEnabled = tap.isEnabled
        refreshTapInterest()
        // The tap thread may have replaced this tap meanwhile, which disables
        // it; that says nothing about the tap in use now.
        return isEnabled || lock.withLock { eventTap !== tap }
    }

    /// Safe at any point of start-up: a worker that has not published its run
    /// loop yet sees the new generation and never runs its tap.
    func stop() {
        let loop = lock.withLock { () -> CFRunLoop? in
            runGeneration &+= 1
            let current = runLoop
            eventTap?.setEnabled(false)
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
        let interest = lock.withLock { EventInterest(snapshot: snapshot) }
        guard let tap = installTap(Self.eventMask(for: interest), self)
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

        guard let currentLoop = CFRunLoopGetCurrent() else { return }
        let isCurrent = lock.withLock { () -> Bool in
            guard runGeneration == generation else { return false }
            eventTap = tap
            tapInterest = interest
            runLoop = currentLoop
            return true
        }
        guard isCurrent else {
            tap.invalidate()
            return
        }
        var attached = AttachedEventTap(tap, to: currentLoop)
        tap.setEnabled(true)
        if lock.withLock({ runGeneration == generation }) { onStatus(.running) }
        // The snapshot may have changed since the mask was built; afterwards
        // `refreshTapInterest` ends a pass early to ask for another look.
        var checksInterest = true
        // Bounded waits re-check the generation, so even a stop that lands
        // before this loop starts running ends it within a second.
        while lock.withLock({ runGeneration == generation }) {
            if checksInterest {
                attached = matchingTap(attached, loop: currentLoop, generation: generation)
                checksInterest = false
                continue
            }
            let result = CFRunLoopRunInMode(.defaultMode, 1, false)
            if result == .finished { break }
            checksInterest = result == .stopped
        }
        attached.detach()
        lock.withLock {
            // A restart may already have installed the next tap.
            if eventTap === attached.tap { eventTap = nil }
            if runLoop === currentLoop { runLoop = nil }
        }
    }
}

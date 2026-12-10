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
}

private let keyFlowEventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let engine = Unmanaged<KeyboardEngine>.fromOpaque(userInfo).takeUnretainedValue()
    return engine.handle(type: type, event: event)
}

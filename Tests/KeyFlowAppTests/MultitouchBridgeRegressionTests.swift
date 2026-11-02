import Foundation
import Testing

@testable import KeyFlowApp

/// Drives the native frame filter with synthetic frames. No device is opened; the
/// suite is serialized because the bridge holds one global client.
@Suite("Multitouch native bridge", .serialized)
struct MultitouchBridgeRegressionTests {
    @Test("Studio inspection forwards stationary frames at the 60 Hz ceiling")
    func inspectionForwardsStationaryFrames() {
        let stillFinger = [touch(0, x: 0.5, y: 0.5)]
        func forwardedCount(_ policy: RawMultitouchCapturePolicy) -> Int {
            let collector = runAttached(policy: policy) {
                for timestamp in [1.0, 1.01, 1.02, 1.04] {
                    RawMultitouchProvider.deliverFrameForTesting(stillFinger, timestamp: timestamp)
                }
                RawMultitouchProvider.deliverFrameForTesting([], timestamp: 1.05)
            }
            return collector.frames.count
        }

        // Start, two throttled stationary samples (1.01 is inside the interval), release.
        #expect(forwardedCount(.inspection) == 4)
        #expect(forwardedCount(.normal(movementContactCounts: [1])) == 2)
    }

    @Test("The capture policy stored before attach governs the first native frame")
    func storedPolicyGovernsFirstFrame() {
        let twoFingers = [touch(0, x: 0.3, y: 0.5), touch(1, x: 0.5, y: 0.5)]
        let subscribed = runAttached(policy: .normal(movementContactCounts: [2])) {
            RawMultitouchProvider.deliverFrameForTesting(twoFingers, timestamp: 1)
            RawMultitouchProvider.deliverFrameForTesting([], timestamp: 1.1)
        }
        let unsubscribed = runAttached(policy: .normal()) {
            RawMultitouchProvider.deliverFrameForTesting(twoFingers, timestamp: 1)
            RawMultitouchProvider.deliverFrameForTesting([], timestamp: 1.1)
        }

        #expect(subscribed.frames.map(\.points.count) == [2, 0])
        #expect(unsubscribed.frames.isEmpty)
    }

    @Test("A run of implausible frames disables forwarding with one typed fault")
    func implausibleRunDisablesForwarding() {
        let fourFingers = (0..<4).map { touch(Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.4) }
        let invalidFrames: [[RawTouchPoint]] = [
            [touch(0, x: 0.5, y: 0.5, state: 99)],
            [touch(0, x: 3, y: 0.5)],
            [touch(0, x: .nan, y: 0.5)],
            (0..<33).map { touch(Int32($0), x: 0.5, y: 0.5) },
        ]
        for invalid in invalidFrames {
            let collector = runAttached(policy: .normal()) {
                for index in 0..<16 {
                    RawMultitouchProvider.deliverFrameForTesting(invalid, timestamp: 1 + Double(index) / 100)
                }
                RawMultitouchProvider.deliverFrameForTesting(fourFingers, timestamp: 2)
                RawMultitouchProvider.deliverFrameForTesting(invalid, timestamp: 2.1)
            }
            #expect(collector.faults == [.implausibleFrames])
            #expect(collector.frames.isEmpty)
        }
    }

    @Test("Isolated implausible frames are dropped without disabling the provider")
    func isolatedGlitchesAreDropped() {
        let fourFingers = (0..<4).map { touch(Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.4) }
        let glitch = [touch(0, x: 0.5, y: 0.5, state: -1)]
        let collector = runAttached(policy: .normal()) {
            for round in 0..<2 {
                for index in 0..<15 {
                    RawMultitouchProvider.deliverFrameForTesting(glitch, timestamp: Double(round) + Double(index) / 100)
                }
                RawMultitouchProvider.deliverFrameForTesting(fourFingers, timestamp: Double(round) + 0.5)
                RawMultitouchProvider.deliverFrameForTesting([], timestamp: Double(round) + 0.6)
            }
        }

        #expect(collector.faults.isEmpty)
        #expect(collector.frames.map(\.points.count) == [4, 0, 4, 0])
    }

    @Test("Stop waits for an in-flight frame callback, then releases the retained provider")
    func stopDrainsInFlightCallback() {
        let entered = DispatchSemaphore(value: 0)
        let proceed = DispatchSemaphore(value: 0)
        let stopReturned = DispatchSemaphore(value: 0)
        let callbackFinished = LockedFlag()
        let box = WeakProviderBox()
        do {
            let provider = RawMultitouchProvider(onFrame: { _ in
                entered.signal()
                proceed.wait()
                callbackFinished.set()
            })
            #expect(provider.attachForTesting())
            box.provider = provider
        }
        // The bridge holds the only reference while a client is attached.
        #expect(box.provider != nil)

        let frame = (0..<4).map { touch(Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.4) }
        DispatchQueue.global().async {
            RawMultitouchProvider.deliverFrameForTesting(frame, timestamp: 1)
        }
        #expect(entered.wait(timeout: .now() + 5) == .success)
        DispatchQueue.global().async {
            box.provider?.stop()
            stopReturned.signal()
        }

        #expect(stopReturned.wait(timeout: .now() + 0.2) == .timedOut)
        #expect(!callbackFinished.value)
        proceed.signal()
        #expect(stopReturned.wait(timeout: .now() + 5) == .success)
        #expect(callbackFinished.value)
        #expect(box.provider == nil)
    }

    private func runAttached(
        policy: RawMultitouchCapturePolicy,
        _ body: () -> Void
    ) -> NativeFrameCollector {
        let collector = NativeFrameCollector()
        let provider = RawMultitouchProvider(
            onFrame: { collector.record($0) },
            onFault: { collector.record($0) }
        )
        provider.updateCapturePolicy(policy)
        #expect(provider.attachForTesting())
        body()
        provider.stop()
        return collector
    }

    private func touch(_ identifier: Int32, x: Double, y: Double, state: Int32 = 4) -> RawTouchPoint {
        RawTouchPoint(identifier: identifier, state: state, x: x, y: y, size: 1)
    }
}

private final class NativeFrameCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedFrames: [RawTouchFrame] = []
    private var recordedFaults: [MultitouchProviderIssue] = []

    var frames: [RawTouchFrame] { lock.withLock { recordedFrames } }
    var faults: [MultitouchProviderIssue] { lock.withLock { recordedFaults } }

    func record(_ frame: RawTouchFrame) { lock.withLock { recordedFrames.append(frame) } }
    func record(_ fault: MultitouchProviderIssue) { lock.withLock { recordedFaults.append(fault) } }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var isSet = false

    var value: Bool { lock.withLock { isSet } }
    func set() { lock.withLock { isSet = true } }
}

private final class WeakProviderBox: @unchecked Sendable {
    weak var provider: RawMultitouchProvider?
}

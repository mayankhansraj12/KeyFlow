import Foundation
import Testing

@testable import KeyFlowApp

/// Synthetic trackpads driven through the native device lifecycle and frame
/// filter. These tests extend the serialized bridge suite because the bridge
/// holds one global client and device set.
extension MultitouchBridgeRegressionTests {
    @Test("Every listed trackpad opens, a Magic Mouse is skipped, and the default is the fallback")
    func everyTrackpadOpens() {
        let devices = [
            SyntheticTrackpad(familyID: 128), SyntheticTrackpad(familyID: 112), SyntheticTrackpad(familyID: 105),
        ]
        let listed = DeviceSetHarness(devices)
        #expect(listed.started)
        #expect((0..<3).map(RawMultitouchProvider.isSyntheticTrackpadStarted) == [true, false, true])
        listed.stop()
        #expect((0..<3).map(RawMultitouchProvider.isSyntheticTrackpadStarted) == [false, false, false])

        let unlisted = DeviceSetHarness(devices, listed: false)
        #expect(unlisted.started)
        #expect((0..<3).map(RawMultitouchProvider.isSyntheticTrackpadStarted) == [true, false, false])
        unlisted.stop()

        // A list with no classifiable trackpad falls back to the default device.
        let miceOnly = DeviceSetHarness([SyntheticTrackpad(familyID: 112), SyntheticTrackpad(familyID: 113)])
        #expect(miceOnly.started)
        #expect((0..<2).map(RawMultitouchProvider.isSyntheticTrackpadStarted) == [true, false])
        miceOnly.stop()
    }

    @Test("A trackpad that fails to start leaves the others running")
    func failedStartIsPerDevice() {
        let partial = DeviceSetHarness([SyntheticTrackpad(startStatus: 5), SyntheticTrackpad(familyID: 129)])
        #expect(partial.started)
        #expect(partial.provider.lastStartIssue == nil)
        #expect(!RawMultitouchProvider.isSyntheticTrackpadStarted(0))
        RawMultitouchProvider.deliverFrameForTesting(fingers(3), timestamp: 1, device: 1)
        RawMultitouchProvider.deliverFrameForTesting([], timestamp: 1.1, device: 1)
        partial.stop()
        #expect(partial.collector.frames.map(\.points.count) == [3, 0])

        let failed = DeviceSetHarness([SyntheticTrackpad(startStatus: 5), SyntheticTrackpad(startStatus: 7)])
        #expect(!failed.started)
        #expect(failed.provider.lastStartIssue == .startFailed)
        #expect(!RawMultitouchProvider.isSyntheticTrackpadStarted(1))
    }

    @Test("One trackpad owns the stream until its release; contacts never merge across devices")
    func streamOwnershipIsExclusive() {
        let harness = DeviceSetHarness([
            SyntheticTrackpad(width: 16_000, height: 10_000), SyntheticTrackpad(width: 12_000, height: 10_000),
        ])
        RawMultitouchProvider.deliverFrameForTesting(fingers(3), timestamp: 1, device: 0)
        RawMultitouchProvider.deliverFrameForTesting(fingers(4), timestamp: 1.02, device: 1)
        RawMultitouchProvider.deliverFrameForTesting(fingers(3, x: 0.5), timestamp: 1.04, device: 0)
        RawMultitouchProvider.deliverFrameForTesting([], timestamp: 1.06, device: 0)
        // Device 1 touched during device 0's lifecycle, so it waits for its own release.
        RawMultitouchProvider.deliverFrameForTesting(fingers(4, x: 0.5), timestamp: 1.08, device: 1)
        RawMultitouchProvider.deliverFrameForTesting([], timestamp: 1.1, device: 1)
        RawMultitouchProvider.deliverFrameForTesting(fingers(5), timestamp: 1.2, device: 1)
        #expect(harness.provider.surfaceAspectRatio == 1.2)
        RawMultitouchProvider.deliverFrameForTesting([], timestamp: 1.3, device: 1)
        harness.stop()

        let frames = harness.collector.frames
        #expect(frames.map(\.points.count) == [3, 3, 0, 5, 0])
        #expect(frames.map(\.surfaceAspectRatio) == [1.6, 1.6, 1.6, 1.2, 1.2])
        // Each lifecycle's trackpad is reported before its first frame.
        #expect(
            harness.collector.events == [
                "surface 1.6", "frame 3", "frame 3", "frame 0", "surface 1.2", "frame 5", "frame 0",
            ])
    }

    @Test("Implausible frames disable only the failing trackpad and end its lifecycle")
    func implausibleDeviceIsIsolated() {
        let harness = DeviceSetHarness([SyntheticTrackpad(), SyntheticTrackpad()])
        let invalid = [RawTouchPoint(identifier: 0, state: 99, x: 0.5, y: 0.5, size: 1)]
        RawMultitouchProvider.deliverFrameForTesting(fingers(3), timestamp: 1, device: 1)
        for index in 0..<16 {
            RawMultitouchProvider.deliverFrameForTesting(invalid, timestamp: 1.1 + Double(index) / 100, device: 1)
        }
        RawMultitouchProvider.deliverFrameForTesting(fingers(4), timestamp: 2, device: 1)
        RawMultitouchProvider.deliverFrameForTesting(fingers(3), timestamp: 2.1, device: 0)
        RawMultitouchProvider.deliverFrameForTesting([], timestamp: 2.2, device: 0)
        #expect(harness.collector.faults.isEmpty)
        #expect(harness.collector.frames.map(\.points.count) == [3, 0, 3, 0])

        for index in 0..<16 {
            RawMultitouchProvider.deliverFrameForTesting(invalid, timestamp: 3 + Double(index) / 100, device: 0)
        }
        harness.stop()
        #expect(harness.collector.faults == [.implausibleFrames])
    }

    @Test("The provider reports a stopped trackpad so recovery can reopen the set")
    func stoppedTrackpadIsReported() {
        let harness = DeviceSetHarness([SyntheticTrackpad(), SyntheticTrackpad()])
        #expect(harness.provider.isDeviceRunning)
        RawMultitouchProvider.setSyntheticTrackpadRunning(1, false)
        #expect(!harness.provider.isDeviceRunning)
        harness.stop()
        #expect(harness.provider.isDeviceRunning)
        #expect(harness.provider.surfaceAspectRatio == nil)
    }

    @Test("Click-only counts forward lifecycle boundaries, never movement or still frames")
    func boundaryCaptureForwardsOnlyBoundaries() {
        let harness = DeviceSetHarness(
            [SyntheticTrackpad()],
            policy: .normal(movementContactCounts: [4], boundaryContactCounts: [3])
        )
        for (index, x) in [0.3, 0.32, 0.36, 0.42, 0.42].enumerated() {
            RawMultitouchProvider.deliverFrameForTesting(fingers(3, x: x), timestamp: 1 + Double(index) / 30, device: 0)
        }
        RawMultitouchProvider.deliverFrameForTesting(fingers(2, x: 0.45), timestamp: 1.3, device: 0)
        RawMultitouchProvider.deliverFrameForTesting(fingers(2, x: 0.6), timestamp: 1.4, device: 0)
        RawMultitouchProvider.deliverFrameForTesting([], timestamp: 1.5, device: 0)
        // A movement count still forwards its movement.
        RawMultitouchProvider.deliverFrameForTesting(fingers(4, x: 0.3), timestamp: 2, device: 0)
        RawMultitouchProvider.deliverFrameForTesting(fingers(4, x: 0.4), timestamp: 2.1, device: 0)
        RawMultitouchProvider.deliverFrameForTesting([], timestamp: 2.2, device: 0)
        harness.stop()

        #expect(harness.collector.frames.map(\.points.count) == [3, 2, 0, 4, 4, 0])
        // A count is never both: movement capture already forwards its boundaries.
        let policy = RawMultitouchCapturePolicy.normal(movementContactCounts: [4], boundaryContactCounts: [3, 4])
        #expect(policy.boundaryContactCounts == [3])
    }

    private func fingers(_ count: Int, x: Double = 0.3) -> [RawTouchPoint] {
        (0..<count).map { RawTouchPoint(identifier: Int32($0), state: 4, x: x + Double($0) * 0.08, y: 0.4, size: 1) }
    }
}

/// Starts a provider on synthetic trackpads and records what reaches Swift.
private struct DeviceSetHarness {
    let provider: RawMultitouchProvider
    let collector = DeviceFrameCollector()
    let started: Bool

    init(
        _ devices: [SyntheticTrackpad],
        listed: Bool = true,
        policy: RawMultitouchCapturePolicy = .normal()
    ) {
        let sink = collector
        provider = RawMultitouchProvider(
            onFrame: { sink.record($0) },
            onFault: { sink.record($0) }
        )
        provider.observeSurfaceAspectRatioChanges { sink.recordSurface($0) }
        provider.updateCapturePolicy(policy)
        started = provider.startForTesting(devices, listed: listed)
    }

    func stop() {
        provider.stop()
    }
}

private final class DeviceFrameCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedFrames: [RawTouchFrame] = []
    private var recordedFaults: [MultitouchProviderIssue] = []
    private var recordedEvents: [String] = []

    var frames: [RawTouchFrame] { lock.withLock { recordedFrames } }
    var faults: [MultitouchProviderIssue] { lock.withLock { recordedFaults } }
    var events: [String] { lock.withLock { recordedEvents } }

    func record(_ frame: RawTouchFrame) {
        lock.withLock {
            recordedFrames.append(frame)
            recordedEvents.append("frame \(frame.points.count)")
        }
    }

    func record(_ fault: MultitouchProviderIssue) { lock.withLock { recordedFaults.append(fault) } }

    func recordSurface(_ aspectRatio: Double?) {
        lock.withLock { recordedEvents.append("surface \(aspectRatio.map { "\($0)" } ?? "nil")") }
    }
}

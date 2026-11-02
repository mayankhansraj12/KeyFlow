import Foundation
import KeyFlowCore
import KeyFlowMultitouchBridge

struct RawTouchPoint: Sendable {
    let identifier: Int32
    let state: Int32
    let x: CGFloat
    let y: CGFloat
    let size: CGFloat
}

struct RawTouchFrame: Sendable {
    let points: [RawTouchPoint]
    let timestamp: TimeInterval
    /// Bounded width ÷ height of the trackpad that sent the frame. Nil when the
    /// sender does not know it (synthetic frames), so recognition keeps its geometry.
    var surfaceAspectRatio: Double? = nil
}

/// The provider surface the lifecycle controller depends on, so start, stop,
/// restart and fault handling can be exercised without MultitouchSupport.
protocol MultitouchProviding: AnyObject, Sendable {
    var availabilityIssue: MultitouchProviderIssue? { get }
    var lastStartIssue: MultitouchProviderIssue? { get }
    /// False once a started device reports it stopped (for example after sleep).
    var isDeviceRunning: Bool { get }
    /// Physical sensor width divided by height of the trackpad that owns the frame
    /// stream (else the last owner, else the first trackpad), when it reports its size.
    var surfaceAspectRatio: Double? { get }
    func start() -> Bool
    func stop()
    func updateCapturePolicy(_ policy: RawMultitouchCapturePolicy)
    /// Registers a handler called on the frame thread, before the first frame of a
    /// lifecycle whose trackpad has a different aspect ratio than the previous one.
    func observeSurfaceAspectRatioChanges(_ handler: @escaping @Sendable (Double?) -> Void)
}

extension MultitouchProviding {
    func observeSurfaceAspectRatioChanges(_ handler: @escaping @Sendable (Double?) -> Void) {}
}

typealias MultitouchProviderFactory =
    @MainActor (
        _ onFrame: @escaping @Sendable (RawTouchFrame) -> Void,
        _ onFault: @escaping @Sendable (MultitouchProviderIssue) -> Void
    ) -> any MultitouchProviding

final class RawMultitouchProvider: MultitouchProviding, @unchecked Sendable {
    private let onFrame: @Sendable (RawTouchFrame) -> Void
    private let onFault: @Sendable (MultitouchProviderIssue) -> Void
    // The gate and observer are touched by the native callback thread and by start/stop.
    private let frameGateLock = NSLock()
    private var frameGate = RawTouchFrameGate()
    private var surfaceObserver: (@Sendable (Double?) -> Void)?
    // Main actor only.
    private var capturePolicy: RawMultitouchCapturePolicy = .normal()
    private var retainedContext: Unmanaged<RawMultitouchProvider>?

    init(
        onFrame: @escaping @Sendable (RawTouchFrame) -> Void,
        onFault: @escaping @Sendable (MultitouchProviderIssue) -> Void = { _ in }
    ) {
        self.onFrame = onFrame
        self.onFault = onFault
    }

    static let make: MultitouchProviderFactory = { onFrame, onFault in
        RawMultitouchProvider(onFrame: onFrame, onFault: onFault)
    }

    var availabilityIssue: MultitouchProviderIssue? {
        switch MultitouchCompatibilityPolicy.evaluate(.current) {
        case .allowed: break
        case let .disabled(reason): return .disabledByCompatibilityPolicy(reason)
        case let .unvalidatedOperatingSystem(majorVersion):
            return .unvalidatedOperatingSystem(majorVersion: majorVersion)
        }
        return Self.issue(for: KFMTGetAvailabilityStatus())
    }

    var isAvailable: Bool { availabilityIssue == nil }

    var isDeviceRunning: Bool { KFMTIsDeviceRunning() }

    var surfaceAspectRatio: Double? {
        var width: Int32 = 0
        var height: Int32 = 0
        guard KFMTGetSurfaceDimensions(&width, &height) else { return nil }
        return Self.aspectRatio(width: width, height: height)
    }

    func observeSurfaceAspectRatioChanges(_ handler: @escaping @Sendable (Double?) -> Void) {
        frameGateLock.withLock { surfaceObserver = handler }
    }

    /// Opens every trackpad. The bridge keeps this provider retained until `stop()`
    /// returns, so a native callback can never reach a released provider.
    func start() -> Bool {
        attach { KFMTStart(rawMultitouchCallback, rawMultitouchFaultCallback, $0) }
    }

    func updateCapturePolicy(_ policy: RawMultitouchCapturePolicy) {
        guard policy != capturePolicy else { return }
        capturePolicy = policy
        applyCapturePolicy()
    }

    var lastStartIssue: MultitouchProviderIssue? {
        Self.issue(for: KFMTGetLastStartStatus())
    }

    func stop() {
        guard let context = retainedContext else { return }
        retainedContext = nil
        // KFMTStop returns only after in-flight frame and fault callbacks finished.
        KFMTStop(context.toOpaque())
        context.release()
        resetFrameGate()
    }

    private func attach(_ start: (UnsafeMutableRawPointer) -> Bool) -> Bool {
        guard retainedContext == nil else { return true }
        resetFrameGate()
        applyCapturePolicy()
        let context = Unmanaged.passRetained(self)
        guard start(context.toOpaque()) else {
            context.release()
            return false
        }
        retainedContext = context
        return true
    }

    private func applyCapturePolicy() {
        KFMTSetCapturePolicy(
            capturePolicy.movementContactMask,
            capturePolicy.stationaryContactMask,
            capturePolicy.boundaryContactMask
        )
    }

    private func resetFrameGate() {
        frameGateLock.withLock { frameGate.reset() }
    }

    fileprivate func receive(
        points: UnsafePointer<KFMTouchPoint>?,
        count: Int32,
        timestamp: Double,
        source: KFMTFrameSource
    ) {
        let delivery = KeyFlowPerformance.begin("FrameDelivery", using: KeyFlowPerformance.input)
        defer { delivery.end() }
        guard count >= 0, count <= 32 else { return }
        let buffer = points.map { UnsafeBufferPointer(start: $0, count: Int(count)) }
        // The native bridge passes only active contacts, so the callback count
        // is already the active count. Avoid a redundant scan on every frame.
        let activeCount = Int(count)
        let aspectRatio = Self.aspectRatio(width: source.surface_width, height: source.surface_height)
        let gate = frameGateLock.withLock { () -> (forwards: Bool, observer: (@Sendable (Double?) -> Void)?) in
            let forwards = frameGate.shouldForward(activeContactCount: activeCount)
            guard forwards, activeCount > 0, frameGate.updateSurface(aspectRatio) else {
                return (forwards, nil)
            }
            return (forwards, surfaceObserver)
        }
        guard gate.forwards else { return }
        // Reported before the lifecycle's first frame, so every consumer sees the
        // owning trackpad's geometry from that frame on.
        gate.observer?(aspectRatio)

        var copied: [RawTouchPoint] = []
        copied.reserveCapacity(activeCount)
        if let buffer {
            for point in buffer {
                copied.append(
                    RawTouchPoint(
                        identifier: point.identifier,
                        state: point.state,
                        x: CGFloat(point.x),
                        y: CGFloat(point.y),
                        size: CGFloat(point.size)
                    )
                )
            }
        }
        onFrame(
            RawTouchFrame(
                points: copied,
                timestamp: timestamp,
                surfaceAspectRatio: GestureSurfaceAspect.bounded(aspectRatio ?? GestureSurfaceAspect.square)
            )
        )
    }

    fileprivate func receiveFault(_ status: KFMTStatus) {
        guard status != KFMTStatus(KFMTStatusDeviceDisabled) else {
            KeyFlowLog.input.error("A trackpad sent implausible frames and was disabled; others keep working")
            return
        }
        onFault(Self.issue(for: status) ?? .implausibleFrames)
    }

    private static func aspectRatio(width: Int32, height: Int32) -> Double? {
        guard width > 0, height > 0 else { return nil }
        let ratio = Double(width) / Double(height)
        return (0.25...4).contains(ratio) ? ratio : nil
    }

    private static func issue(for status: KFMTStatus) -> MultitouchProviderIssue? {
        switch status {
        case KFMTStatus(KFMTStatusAvailable): nil
        case KFMTStatus(KFMTStatusInvalidCallback): .invalidCallback
        case KFMTStatus(KFMTStatusFrameworkUnavailable): .privateFrameworkUnavailable
        case KFMTStatus(KFMTStatusRequiredSymbolsUnavailable): .requiredSymbolsUnavailable
        case KFMTStatus(KFMTStatusDefaultDeviceUnavailable): .defaultDeviceUnavailable
        case KFMTStatus(KFMTStatusImplausibleFrames): .implausibleFrames
        default: .startFailed
        }
    }
}

struct RawTouchFrameGate {
    private(set) var isTrackingGesture = false
    private var reportedSurface: Double??

    mutating func reset() {
        isTrackingGesture = false
        reportedSurface = nil
    }

    mutating func shouldForward(activeContactCount: Int) -> Bool {
        if activeContactCount > 0 {
            isTrackingGesture = true
            return true
        }
        if activeContactCount == 0, isTrackingGesture {
            isTrackingGesture = false
            return true
        }
        return false
    }

    /// Returns true when `aspectRatio` differs from the last reported surface.
    mutating func updateSurface(_ aspectRatio: Double?) -> Bool {
        guard reportedSurface != .some(aspectRatio) else { return false }
        reportedSurface = .some(aspectRatio)
        return true
    }
}

private let rawMultitouchCallback: KFMTFrameCallback = { points, count, timestamp, source, context in
    guard let context else { return }
    let provider = Unmanaged<RawMultitouchProvider>.fromOpaque(context).takeUnretainedValue()
    provider.receive(points: points, count: count, timestamp: timestamp, source: source)
}

private let rawMultitouchFaultCallback: KFMTFaultCallback = { status, context in
    guard let context else { return }
    Unmanaged<RawMultitouchProvider>.fromOpaque(context).takeUnretainedValue().receiveFault(status)
}

#if DEBUG
    /// A trackpad the native bridge simulates for tests. Family 128 is a Magic
    /// Trackpad; 112 is a Magic Mouse, which is never opened from the device list.
    struct SyntheticTrackpad: Sendable {
        var familyID: Int32 = 128
        var width: Int32 = 16_000
        var height: Int32 = 10_000
        var startStatus: Int32 = 0
    }

    extension RawMultitouchProvider {
        /// Attaches to the native frame filter without opening a device.
        func attachForTesting() -> Bool {
            attach { KFMTTestAttachClient(rawMultitouchCallback, rawMultitouchFaultCallback, $0) }
        }

        /// Opens synthetic trackpads through the native device lifecycle. Without a
        /// device list only the first one opens, as the system default device.
        func startForTesting(_ trackpads: [SyntheticTrackpad], listed: Bool = true) -> Bool {
            let devices = trackpads.map {
                KFMTTestDevice(
                    family_id: $0.familyID,
                    surface_width: $0.width,
                    surface_height: $0.height,
                    start_status: $0.startStatus
                )
            }
            return attach { context in
                devices.withUnsafeBufferPointer {
                    KFMTTestStartDevices(
                        $0.baseAddress,
                        Int32($0.count),
                        listed,
                        rawMultitouchCallback,
                        rawMultitouchFaultCallback,
                        context
                    )
                }
            }
        }

        /// Runs synthetic contacts through the same native filter as device frames,
        /// from the attached test client's device or from synthetic trackpad `device`.
        static func deliverFrameForTesting(
            _ points: [RawTouchPoint],
            timestamp: TimeInterval,
            device: Int? = nil
        ) {
            let native = points.map {
                KFMTouchPoint(
                    identifier: $0.identifier,
                    state: $0.state,
                    x: Float($0.x),
                    y: Float($0.y),
                    size: Float($0.size)
                )
            }
            native.withUnsafeBufferPointer {
                if let device {
                    KFMTTestDeliverDeviceFrame(Int32(device), $0.baseAddress, Int32($0.count), timestamp)
                } else {
                    KFMTTestDeliverFrame($0.baseAddress, Int32($0.count), timestamp)
                }
            }
        }

        static func setSyntheticTrackpadRunning(_ device: Int, _ running: Bool) {
            KFMTTestSetDeviceRunning(Int32(device), running)
        }

        static func isSyntheticTrackpadStarted(_ device: Int) -> Bool {
            KFMTTestIsDeviceStarted(Int32(device))
        }
    }
#endif

import Foundation

/// Owns the raw multitouch provider's lifecycle for `GestureMonitor`: the capture
/// policy applied before every native start, capture suspension while paused,
/// restarts after sleep or a device change, retries of device failures, and
/// provider faults. Frame routing stays in `GestureMonitor`.
@MainActor
final class MultitouchProviderController {
    private let makeProvider: MultitouchProviderFactory
    private var provider: (any MultitouchProviding)?
    private var onFrame: (@Sendable (RawTouchFrame) -> Void)?
    private var capturePolicy = RawMultitouchCapturePolicy.normal()
    private var isCapturePaused = false
    private var isSuspended = false
    private var providerGeneration: UInt64 = 0
    private var reportedSurfaceAspectRatio: Double?
    private(set) var status: MultitouchProviderStatus?

    var onStatus: ((MultitouchProviderStatus) -> Void)?
    /// Called whenever frame delivery ends (stop, suspend, restart, fault or a device
    /// that stopped running) so live gesture lifecycles are cancelled, never stranded.
    var onProviderStopped: (() -> Void)?
    /// Called when the aspect ratio of the trackpad that drives the frame stream
    /// differs from the last reported one: after a start, and when another trackpad
    /// takes over the stream for its lifecycle.
    var onSurfaceAspectRatioChanged: ((Double?) -> Void)?

    init(makeProvider: @escaping MultitouchProviderFactory = RawMultitouchProvider.make) {
        self.makeProvider = makeProvider
    }

    var isRunning: Bool { provider != nil }
    /// Physical width divided by height of the trackpad driving the stream, when reported.
    var surfaceAspectRatio: Double? { provider?.surfaceAspectRatio }

    /// True when a restart could produce a working provider: it was requested and is
    /// not disabled for a reason that holds for the rest of this launch.
    var isRestartable: Bool {
        guard onFrame != nil else { return false }
        switch status {
        case .running, .starting, nil: return true
        case let .unavailable(issue), let .failed(issue): return issue.isRecoverable
        }
    }

    func start(onFrame: @escaping @Sendable (RawTouchFrame) -> Void) {
        guard provider == nil else { return }
        self.onFrame = onFrame
        isSuspended = false
        publish(.starting)
        startProvider()
    }

    /// Stops the provider until the next `start`.
    func stop() {
        stopProvider()
        onFrame = nil
        isSuspended = false
    }

    /// Releases the device (system sleep, inactive session) until `restart`. The
    /// keyboard tap is unaffected.
    func suspend() {
        stopProvider()
        isSuspended = onFrame != nil
    }

    /// Recreates the provider after wake or a device change. Statuses are published
    /// only when they change, so restarting a healthy provider is invisible to observers.
    func restart() {
        guard isRestartable else { return }
        stopProvider()
        isSuspended = false
        startProvider()
    }

    /// Periodic recovery: retries a device failure and replaces a provider whose
    /// device reports that it stopped running. A suspended provider stays suspended.
    func recoverIfNeeded() {
        guard isRestartable, !isSuspended else { return }
        if let provider {
            guard !provider.isDeviceRunning else { return }
            stopProvider()
        }
        startProvider()
    }

    func updateCapturePolicy(_ policy: RawMultitouchCapturePolicy) {
        capturePolicy = policy
        provider?.updateCapturePolicy(effectiveCapturePolicy)
    }

    func setCapturePaused(_ paused: Bool) {
        isCapturePaused = paused
        provider?.updateCapturePolicy(effectiveCapturePolicy)
    }

    private var effectiveCapturePolicy: RawMultitouchCapturePolicy {
        isCapturePaused ? .suspended : capturePolicy
    }

    private func startProvider() {
        guard let onFrame else { return }
        providerGeneration &+= 1
        let generation = providerGeneration
        let candidate = makeProvider(onFrame) { [weak self] issue in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.providerFaulted(issue, generation: generation)
                }
            }
        }
        if let issue = candidate.availabilityIssue {
            publish(.unavailable(issue))
            return
        }
        candidate.observeSurfaceAspectRatioChanges { [weak self] aspectRatio in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, generation == self.providerGeneration else { return }
                    self.reportSurfaceAspectRatio(aspectRatio)
                }
            }
        }
        // The snapshot is published before the provider exists at launch, so the
        // stored policy must reach the bridge before the device delivers a frame.
        candidate.updateCapturePolicy(effectiveCapturePolicy)
        guard candidate.start() else {
            let issue = candidate.lastStartIssue ?? .startFailed
            // A missing trackpad is an absence, not a malfunction.
            publish(issue == .defaultDeviceUnavailable ? .unavailable(issue) : .failed(issue))
            return
        }
        provider = candidate
        publish(.running)
        reportSurfaceAspectRatio(candidate.surfaceAspectRatio)
    }

    private func reportSurfaceAspectRatio(_ aspectRatio: Double?) {
        guard aspectRatio != reportedSurfaceAspectRatio else { return }
        reportedSurfaceAspectRatio = aspectRatio
        onSurfaceAspectRatioChanged?(aspectRatio)
    }

    private func stopProvider() {
        providerGeneration &+= 1
        provider?.stop()
        provider = nil
        onProviderStopped?()
    }

    private func providerFaulted(_ issue: MultitouchProviderIssue, generation: UInt64) {
        guard generation == providerGeneration, provider != nil else { return }
        stopProvider()
        KeyFlowLog.input.error(
            "Raw multitouch provider disabled: \(issue.diagnosticsDescription, privacy: .public)"
        )
        publish(.unavailable(issue))
    }

    private func publish(_ newStatus: MultitouchProviderStatus) {
        guard newStatus != status else { return }
        status = newStatus
        onStatus?(newStatus)
    }
}

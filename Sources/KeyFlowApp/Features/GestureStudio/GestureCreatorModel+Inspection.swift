import Foundation
import KeyFlowCore

extension GestureCreatorModel {
    /// Requests live input for the Creator. Calling it again with another
    /// rate (Reduce Motion) restarts input without discarding the draft.
    func start(maximumFramesPerSecond: Int) {
        if inspection.isActive, inspection.requestedFramesPerSecond != maximumFramesPerSecond {
            cancelInFlightRecording(message: nil)
        }
        inspection.request(maximumFramesPerSecond: maximumFramesPerSecond)
        if !inspection.isActive { isInspecting = false }
        startInspectionIfAvailable()
    }

    func retryInspection() {
        startInspectionIfAvailable()
    }

    /// Releases touch input when the Creator leaves the screen. Accepted
    /// examples and a qualified draft stay in memory until the Studio window
    /// closes; only an attempt that was still being recorded is discarded.
    func suspendInspection() {
        cancelInFlightRecording(message: nil)
        inspection.withdraw()
        clearLiveTouch()
    }

    /// Releases input while the Studio window is in the background, so the
    /// rest of KeyFlow keeps working, and resumes when it returns.
    func setWindowActive(_ isActive: Bool) {
        if !isActive, inspection.isActive {
            cancelInFlightRecording(
                message: "Recording paused while Gesture Studio is in the background. Arm the example again."
            )
        }
        inspection.setWindowActive(isActive)
        if isActive {
            startInspectionIfAvailable()
        } else if inspection.isRequested {
            clearLiveTouch()
        }
    }

    func startInspectionIfAvailable() {
        guard inspection.isRequested, !inspection.isActive else { return }
        guard inspection.multitouchStatus == .running else {
            statusMessage = providerStatusDescription
            return
        }
        guard !inspection.isPaused else {
            statusMessage = "Resume KeyFlow to record a gesture."
            return
        }
        switch inspection.begin() {
        case .started:
            isInspecting = true
            syncPhysicalClickCapture()
            if stage == .configure {
                statusMessage = "Touch input is ready. Record the first example when you are ready."
            }
        case .suspended:
            break
        case .busy:
            statusMessage = "Another gesture tool is using touch input. Close it, then retry."
        }
    }

    /// Explains why input is waiting. The inspection controller restarts it
    /// once KeyFlow is resumed or the provider is running again.
    func refreshInspectionAvailability() {
        guard inspection.isRequested, !inspection.isActive, !inspection.isInputAvailable else { return }
        statusMessage =
            observedPaused
            ? "Resume KeyFlow to record a gesture."
            : providerStatusDescription
    }

    /// The runtime ended input (pause, settings change, provider stop). Only
    /// an attempt in progress is reported; a save or learned-pattern message
    /// stays visible while input reconnects.
    func handleInspectionInterruption() {
        cancelInFlightRecording(message: "Touch input was interrupted. Arm the example again.")
        clearLiveTouch()
    }

    /// Physical clicks are consumed only while an armed example could be a
    /// click with the selected finger count: before the first example any
    /// family is possible, afterwards only a learned physical click.
    func syncPhysicalClickCapture() {
        let expectsClick: Bool = {
            guard isArmed, !requiresReleaseBeforeRecording, stage == .positiveExamples else {
                return false
            }
            guard let selectedIntent else { return true }
            return selectedIntent == .physicalClick
        }()
        inspection.setPhysicalClickCapture(fingerCount: expectsClick ? fingerCount : nil)
    }

    private var providerStatusDescription: String {
        switch observedMultitouchStatus {
        case .starting: "Trackpad input is starting…"
        case .running: "Trackpad input is available."
        case let .unavailable(issue), let .failed(issue): issue.userFacingDescription
        }
    }

    private func cancelInFlightRecording(message: String?) {
        guard isArmed || recorder != nil else { return }
        recorder?.destroy()
        recorder = nil
        isArmed = false
        requiresReleaseBeforeRecording = false
        if let message { statusMessage = message }
    }

    private func clearLiveTouch() {
        isInspecting = false
        snapshot = nil
        trailAccumulator.reset()
        trails = [:]
    }
}

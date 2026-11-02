import AppKit
import Foundation
import KeyFlowCore

@MainActor
protocol ActionExecuting: AnyObject {
    func execute(_ action: ActionDefinition, screenshotStorage: ScreenshotStorageSettings) async throws
    func executeContinuousVolume(_ action: ActionDefinition, stepCount: Int, stepPercentage: Int) throws
    func updateVolumeHUDAppearance(_ preferences: OverlayAppearancePreferences)
    func updateVolumeHUDPercentageAlignment(_ alignment: SoundBarPercentageAlignment)
    func previewVolumeHUD()
}

@MainActor
protocol VolumeHUDControlling: AnyObject {
    func prepare()
    func updateAppearance(_ preferences: OverlayAppearancePreferences)
    func updatePercentageAlignment(_ alignment: SoundBarPercentageAlignment)
    func show(level: Double)
}

extension ActionExecuting {
    func execute(_ action: ActionDefinition) async throws {
        try await execute(action, screenshotStorage: .default)
    }

    func updateVolumeHUDAppearance(_: OverlayAppearancePreferences) {}
    func updateVolumeHUDPercentageAlignment(_: SoundBarPercentageAlignment) {}
    func previewVolumeHUD() {}
}

@MainActor
final class ActionExecutor: ActionExecuting {
    private let audioController: any AudioControlling
    private let mediaKeyController: any MediaKeyControlling
    private let volumeHUD: any VolumeHUDControlling
    private let screenshots: ScreenshotActionExecutor

    init(
        syntheticMarker: Int64,
        audioController: (any AudioControlling)? = nil,
        mediaKeyController: (any MediaKeyControlling)? = nil,
        volumeHUD: (any VolumeHUDControlling)? = nil,
        screenshots: ScreenshotActionExecutor? = nil
    ) {
        self.audioController = audioController ?? SystemAudioController()
        self.mediaKeyController = mediaKeyController ?? SystemMediaKeyController()
        self.volumeHUD = volumeHUD ?? SystemVolumeHUDController()
        self.screenshots =
            screenshots ?? ScreenshotActionExecutor(system: SystemScreenshotAccess(syntheticMarker: syntheticMarker))
        self.volumeHUD.prepare()
    }

    func updateVolumeHUDAppearance(_ preferences: OverlayAppearancePreferences) {
        volumeHUD.updateAppearance(preferences)
    }

    func updateVolumeHUDPercentageAlignment(_ alignment: SoundBarPercentageAlignment) {
        volumeHUD.updatePercentageAlignment(alignment)
    }

    func previewVolumeHUD() {
        // Exercise the widest percentage label in the on-screen appearance preview.
        volumeHUD.show(level: 1)
    }

    func execute(_ action: ActionDefinition, screenshotStorage: ScreenshotStorageSettings) async throws {
        switch action.kind {
        case .launchApplication:
            let value = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            let url: URL?
            if value.hasPrefix("/") {
                url = URL(fileURLWithPath: value)
            } else {
                url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: value)
            }
            guard let url else { throw ActionExecutionError.applicationNotFound }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)

        case .toggleMute:
            let state = try audioController.toggleMute()
            volumeHUD.show(level: state.isMuted ? 0 : Double(state.volume))

        case .playPause:
            guard mediaKeyController.pressPlayPause() else {
                throw ActionExecutionError.eventCreationFailed
            }

        case .captureScreenshot:
            try await captureScreenshot(interactive: false, storage: screenshotStorage)

        case .captureSelectionScreenshot:
            try await captureScreenshot(interactive: true, storage: screenshotStorage)

        case .windowSwitcher:
            throw ActionExecutionError.interactiveGestureRequired

        case .openURL, .typeText, .volumeUp, .volumeDown:
            // These kinds stay decodable for old configurations, but no trigger can
            // run them one-shot: URL and text actions were retired, and volume runs
            // only through executeContinuousVolume.
            throw ActionExecutionError.unsupportedAction(action.kind)
        }
    }

    func executeContinuousVolume(
        _ action: ActionDefinition,
        stepCount: Int,
        stepPercentage: Int
    ) throws {
        guard stepCount > 0 else { return }
        let volume: Float32
        switch action.kind {
        case .volumeUp:
            volume = try audioController.adjustVolume(
                up: true,
                stepCount: stepCount,
                stepPercentage: stepPercentage
            )
        case .volumeDown:
            volume = try audioController.adjustVolume(
                up: false,
                stepCount: stepCount,
                stepPercentage: stepPercentage
            )
        default:
            return
        }
        volumeHUD.show(level: Double(volume))
    }

    private func captureScreenshot(interactive: Bool, storage: ScreenshotStorageSettings) async throws {
        let performance = KeyFlowPerformance.begin("CaptureScreenshot", using: KeyFlowPerformance.screenshots)
        defer { performance.end() }
        try await screenshots.capture(interactive: interactive, storage: storage)
    }
}

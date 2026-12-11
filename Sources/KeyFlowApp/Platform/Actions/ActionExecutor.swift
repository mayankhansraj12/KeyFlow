import AppKit
import Combine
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

/// The performers behind the action library, each behind a protocol so tests
/// can replace it.
@MainActor
struct ActionPerformers {
    var keystrokes: any KeystrokePosting
    var opener: any ResourceOpening
    var shortcuts: any ShortcutsRunning
    var systemCommands: any SystemCommandPerforming
    var keepAwake: SystemKeepAwakeController
    var windowLayouts = WindowLayoutPerformer()
    var text: any TextInserting
    var sequences = SequenceRunner()

    static func system(syntheticMarker: Int64) -> ActionPerformers {
        let keystrokes = SystemKeystrokePoster(syntheticMarker: syntheticMarker)
        let opener = SystemResourceOpener()
        let keepAwake = SystemKeepAwakeController()
        return ActionPerformers(
            keystrokes: keystrokes,
            opener: opener,
            shortcuts: SystemShortcutsRunner(),
            systemCommands: SystemCommandPerformer(
                keystrokes: keystrokes,
                opener: opener,
                microphone: SystemMicrophoneMuteController(),
                keepAwake: keepAwake
            ),
            keepAwake: keepAwake,
            text: SystemTextInserter(syntheticMarker: syntheticMarker)
        )
    }
}

@MainActor
final class ActionExecutor: ActionExecuting {
    private let audioController: any AudioControlling
    private let mediaKeyController: any MediaKeyControlling
    private let volumeHUD: any VolumeHUDControlling
    private let screenshots: ScreenshotActionExecutor
    private let performers: ActionPerformers
    /// Launches, opens, and shortcuts ignore a repeat while the first is running.
    private var running: Set<String> = []

    /// Kept awake by the Keep Mac Awake system control; shown on Overview.
    var keepAwake: SystemKeepAwakeController { performers.keepAwake }
    /// Gap and repeat settings for Move Window, read when a layout runs.
    var windowManagementSettings: @MainActor () -> WindowManagementSettings = { .default }
    /// Keeps the model's pause observation alive for as long as the executor.
    var pauseObservation: AnyCancellable?
    /// Looks up a sequence by identifier when a Run Sequence action runs.
    var sequenceLookup: @MainActor (UUID) -> ActionSequence? = { _ in nil }

    /// Stops every running sequence, for pause, sleep, and quit.
    func cancelRunningSequences() {
        performers.sequences.cancelAll()
    }

    var runningSequenceCount: Int { performers.sequences.runningCount }

    init(
        syntheticMarker: Int64,
        audioController: (any AudioControlling)? = nil,
        mediaKeyController: (any MediaKeyControlling)? = nil,
        volumeHUD: (any VolumeHUDControlling)? = nil,
        screenshots: ScreenshotActionExecutor? = nil,
        performers: ActionPerformers? = nil
    ) {
        self.audioController = audioController ?? SystemAudioController()
        self.mediaKeyController = mediaKeyController ?? SystemMediaKeyController()
        self.volumeHUD = volumeHUD ?? SystemVolumeHUDController()
        self.screenshots =
            screenshots ?? ScreenshotActionExecutor(system: SystemScreenshotAccess(syntheticMarker: syntheticMarker))
        self.performers = performers ?? .system(syntheticMarker: syntheticMarker)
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

        case .sendKeystroke:
            guard let keyStroke = action.keyStroke, performers.keystrokes.post(keyStroke) else {
                throw ActionExecutionError.eventCreationFailed
            }

        case .openLink:
            let value = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ActionArgumentValidator.isOpenableLink(value), let url = URL(string: value) else {
                throw ActionExecutionError.invalidArgument
            }
            try await exclusively("link:\(value)") { try await performers.opener.open(url) }

        case .openFile:
            let path = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard path.hasPrefix("/") else { throw ActionExecutionError.invalidArgument }
            guard performers.opener.fileExists(at: path) else { throw ActionExecutionError.fileNotFound }
            try await exclusively("file:\(path)") {
                try await performers.opener.open(URL(fileURLWithPath: path))
            }

        case .mediaControl:
            guard let command = MediaCommand(rawValue: action.value) else {
                throw ActionExecutionError.invalidArgument
            }
            guard mediaKeyController.press(command) else { throw ActionExecutionError.eventCreationFailed }

        case .systemControl:
            guard let command = SystemCommand(rawValue: action.value) else {
                throw ActionExecutionError.invalidArgument
            }
            try await performers.systemCommands.perform(command)

        case .runShortcut:
            let name = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw ActionExecutionError.invalidArgument }
            try await exclusively("shortcut:\(name)") { try await performers.shortcuts.run(named: name) }

        case .insertText:
            guard !action.value.isEmpty else { throw ActionExecutionError.invalidArgument }
            try await performers.text.insert(action.value)

        case .runSequence:
            guard let id = UUID(uuidString: action.value) else { throw ActionExecutionError.invalidArgument }
            guard let sequence = sequenceLookup(id), ActionSequenceValidator.validate(sequence).isEmpty else {
                throw SequenceRunner.RunError.missingSequence
            }
            try await performers.sequences.run(sequence) { [weak self] step in
                guard ActionCatalog.allows(step.kind, in: .sequenceStep) else {
                    throw ActionExecutionError.invalidArgument
                }
                try await self?.execute(step)
            }

        case .windowLayout:
            guard let layout = WindowLayout(rawValue: action.value) else {
                throw ActionExecutionError.invalidArgument
            }
            try await performers.windowLayouts.perform(layout, settings: windowManagementSettings())

        case .openURL, .typeText, .volumeUp, .volumeDown:
            // These kinds stay decodable for old configurations, but no trigger can
            // run them one-shot: URL and text actions were retired, and volume runs
            // only through executeContinuousVolume.
            throw ActionExecutionError.unsupportedAction(action.kind)
        }
    }

    /// Runs `body` unless the same action is already running, in which case
    /// the repeat is ignored rather than queued.
    private func exclusively(_ key: String, _ body: () async throws -> Void) async throws {
        guard running.insert(key).inserted else { return }
        defer { running.remove(key) }
        try await body()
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

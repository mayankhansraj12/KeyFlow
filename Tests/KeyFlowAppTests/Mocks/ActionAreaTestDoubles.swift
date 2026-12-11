import AppKit
import CoreAudio
import Foundation
import KeyFlowCore

@testable import KeyFlowApp

/// Builds an AppModel whose system services are all inert test doubles.
@MainActor
struct ActionAreaModelHarness {
    let model: AppModel
    let runtime: MockRuntimeController
    let loginItems: ActionAreaLoginItemService

    init(loginItems: ActionAreaLoginItemService = ActionAreaLoginItemService()) {
        let runtime = MockRuntimeController()
        self.runtime = runtime
        self.loginItems = loginItems
        model = AppModel(
            repository: ActionAreaConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: loginItems,
            actionExecutor: ActionAreaActionExecutor(),
            runtime: runtime,
            diagnosticsExporter: ActionAreaDiagnosticsExporter(),
            windowSwitcher: ActionAreaWindowSwitcher(),
            applicationPresentation: ActionAreaApplicationPresentation(),
            syntheticMarker: 42
        )
    }
}

/// Polls `condition` on the main actor for up to two seconds.
@MainActor
func actionAreaWaitUntil(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<200 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

actor ActionAreaConfigurationStore: ConfigurationStoring {
    func load() async throws -> KeyFlowConfiguration { .init() }
    func save(_: KeyFlowConfiguration) async throws {}
}

@MainActor
final class ActionAreaPermissionService: PermissionServicing {
    func currentStatus() -> PermissionStatus {
        .init(
            accessibilityGranted: true,
            inputMonitoringGranted: true,
            postEventGranted: true,
            screenRecordingGranted: false
        )
    }

    func request(_: SystemPermission) {}
    func resetRegistration(for _: SystemPermission) async throws {}
    func openSettings(for _: SystemPermission) {}
    func revealApplicationInFinder() {}
}

enum ActionAreaTestError: Error {
    case refused
}

@MainActor
final class ActionAreaLoginItemService: LoginItemServicing {
    var status: LoginItemStatus = .disabled
    var statusAfterSet: LoginItemStatus?
    var setError: (any Error)?
    var openSettingsCount = 0

    var isEnabled: Bool { status == .enabled }

    func setEnabled(_ enabled: Bool) throws {
        status = statusAfterSet ?? (enabled ? .enabled : .disabled)
        if let setError { throw setError }
    }

    func openLoginItemsSettings() { openSettingsCount += 1 }
}

@MainActor
final class ActionAreaActionExecutor: ActionExecuting {
    func execute(_: ActionDefinition, screenshotStorage _: ScreenshotStorageSettings) async throws {}
    func executeContinuousVolume(_: ActionDefinition, stepCount _: Int, stepPercentage _: Int) throws {}
}

@MainActor
final class ActionAreaDiagnosticsExporter: DiagnosticsExporting {
    func export(_: DiagnosticsSnapshot) throws -> URL? { nil }
}

@MainActor
final class ActionAreaWindowSwitcher: WindowSwitching {
    func setEnabled(_: Bool) {}
    func update(preferences _: WindowSwitcherPreferences) {}
    func begin(translationX _: Double, translationY _: Double) throws -> WindowSwitcherSession {
        WindowSwitcherSession()
    }
    func update(_: WindowSwitcherSession, translationX _: Double, translationY _: Double) {}
    func finish(_: WindowSwitcherSession, translationX _: Double, translationY _: Double) throws -> Bool {
        false
    }
    func cancel(_: WindowSwitcherSession) {}
}

@MainActor
final class ActionAreaApplicationPresentation: ApplicationPresentationControlling {
    var isHiddenFromDock = false
    func prepareHiddenFromDock(_: Bool) {}
    func relaunch() throws {}
}

@MainActor
final class ActionAreaAudioHardware: CoreAudioAccessing {
    var volume: Float32
    var isMuted: Bool?
    var volumeWrites: [Float32] = []
    var muteWrites: [Bool] = []

    init(volume: Float32, isMuted: Bool?) {
        self.volume = volume
        self.isMuted = isMuted
    }

    func defaultOutputDevice() throws -> AudioObjectID { 7 }
    func validateVolumeControl(on _: AudioObjectID) throws {}
    func setVolume(_ volume: Float32, on _: AudioObjectID) throws {
        self.volume = volume
        volumeWrites.append(volume)
    }
    func currentVolume(on _: AudioObjectID) throws -> Float32 { volume }
    func currentMuteState(on _: AudioObjectID) throws -> Bool? { isMuted }
    func setMuted(_ muted: Bool, on _: AudioObjectID) throws {
        isMuted = muted
        muteWrites.append(muted)
    }
}

@MainActor
final class ActionAreaVolumeHUD: VolumeHUDControlling {
    var levels: [Double] = []
    func prepare() {}
    func updateAppearance(_: OverlayAppearancePreferences) {}
    func updatePercentageAlignment(_: SoundBarPercentageAlignment) {}
    func show(level: Double) { levels.append(level) }
}

@MainActor
final class ActionAreaMediaKeys: MediaKeyControlling {
    var pressCount = 0
    func pressPlayPause() -> Bool {
        pressCount += 1
        return true
    }
}

/// Simulates macOS's screenshot services against temporary folders.
@MainActor
final class ActionAreaScreenshotSystem: ScreenshotSystemAccessing {
    var configurationValue: SystemScreenshotConfiguration
    var shortcutValue: SystemScreenshotShortcut?
    var screenRecording = false
    var displays = 1
    var screenRecordingQueries = 0
    var posted: [ScreenshotKeyCombination] = []
    var onPost: () -> Void = {}
    var screenCaptureArguments: [[String]] = []
    var screenCaptureStatus: Int32 = 0
    var deliveries: [(files: [URL], target: SystemScreenshotTarget)] = []

    init(configuration: SystemScreenshotConfiguration) {
        configurationValue = configuration
    }

    func configuration() -> SystemScreenshotConfiguration { configurationValue }

    func shortcut(interactive: Bool) -> SystemScreenshotShortcut {
        shortcutValue
            ?? .available(
                interactive ? SystemScreenshotShortcuts.defaultSelection : SystemScreenshotShortcuts.defaultFullScreen)
    }

    func screenRecordingGranted() -> Bool {
        screenRecordingQueries += 1
        return screenRecording
    }

    func displayCount() -> Int { displays }

    func post(_ combination: ScreenshotKeyCombination) throws {
        posted.append(combination)
        onPost()
    }

    func runScreenCapture(arguments: [String]) async throws -> Int32 {
        screenCaptureArguments.append(arguments)
        for path in arguments where path.hasPrefix("/") {
            FileManager.default.createFile(atPath: path, contents: Data([0x89, 0x50, 0x4E, 0x47]))
        }
        return screenCaptureStatus
    }

    func deliver(_ files: [URL], to target: SystemScreenshotTarget) async throws {
        deliveries.append((files, target))
    }
}

/// A uniquely named temporary folder removed by `remove()`.
struct ActionAreaTemporaryFolder {
    let url: URL

    init(_ label: String) throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyFlow-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String) -> URL { url.appendingPathComponent(name) }

    @discardableResult
    func write(_ name: String) -> URL {
        let file = file(name)
        FileManager.default.createFile(atPath: file.path, contents: Data([0x89, 0x50, 0x4E, 0x47]))
        return file
    }

    func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

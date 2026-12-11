import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import KeyFlowCore

@testable import KeyFlowApp

/// A real `WindowSwitcherController` driven by in-memory catalog, thumbnail, and presenter
/// doubles. It never touches real windows, Accessibility, SkyLight, or ScreenCaptureKit, and
/// it observes a private notification center instead of the workspace one.
@MainActor
final class SwitcherFixture {
    let windows: [SwitchableWindow]
    let catalog: SwitcherTestCatalog
    let presenter = SwitcherTestPresenter()
    let controller: WindowSwitcherController

    init(
        windowCount: Int,
        center: NotificationCenter = NotificationCenter(),
        edgeRepeatInterval: Duration = .seconds(60)
    ) {
        windows = (0..<windowCount).map { makeSwitchableWindow(id: CGWindowID($0 + 1)) }
        catalog = SwitcherTestCatalog(windows: windows)
        controller = WindowSwitcherController(
            catalog: catalog,
            thumbnails: SwitcherTestThumbnails(),
            presenter: presenter,
            interruptionCenter: center,
            edgeRepeatInterval: edgeRepeatInterval
        )
        controller.setEnabled(true)
    }

    /// The catalog window placed at `index` of the centered grid (three or more windows).
    func windowID(atGridIndex index: Int) -> CGWindowID {
        let initialIndex = WindowSwitcherGridLayout(itemCount: windows.count).preferredInitialIndex
        return windows[(index + windows.count - initialIndex) % windows.count].windowID
    }
}

/// An `AppModel` wired to a real switcher controller and inert in-memory services, so the
/// built-in and custom-gesture switcher drivers can be exercised together.
@MainActor
final class SwitcherAppModelFixture {
    let runtime: MockRuntimeController
    let model: AppModel
    private let builtInMapping = Mapping(
        name: "Switch windows",
        isEnabled: true,
        trigger: .init(kind: .fourFingerHorizontalSwipe),
        action: .init(kind: .windowSwitcher, value: "")
    )
    private let customGestureID = UUID()

    init(controller: WindowSwitcherController) {
        let runtime = MockRuntimeController()
        self.runtime = runtime
        model = AppModel(
            repository: SwitcherTestConfigurationStore(),
            permissionService: SwitcherTestPermissionService(),
            loginItemService: SwitcherTestLoginItemService(),
            actionExecutor: SwitcherTestActionExecutor(),
            runtime: runtime,
            diagnosticsExporter: SwitcherTestDiagnosticsExporter(),
            windowSwitcher: controller,
            applicationPresentation: SwitcherTestApplicationPresentation()
        )
    }

    func sendBuiltIn(_ event: GestureRecognitionEvent) {
        runtime.onInteractiveWindowSwitcher?(builtInMapping, event)
    }

    func sendCustom(_ phase: CustomGestureExecutionPhase) {
        runtime.onCustomGesture?(
            CustomGestureExecutionRequest(
                gestureID: customGestureID,
                definitionRevision: 1,
                displayName: "Custom switcher",
                fingerCount: 3,
                action: ActionDefinition(kind: .windowSwitcher, value: ""),
                activation: .continuousTwoAxis,
                phase: phase
            )
        )
    }
}

@MainActor
func makeSwitchableWindow(id: CGWindowID) -> SwitchableWindow {
    let element = AXUIElementCreateApplication(getpid())
    return SwitchableWindow(
        id: id,
        windowID: id,
        processID: getpid(),
        title: "Window \(id)",
        applicationName: "Test",
        bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
        applicationIcon: NSImage(size: NSSize(width: 16, height: 16)),
        applicationElement: element,
        windowElement: element,
        thumbnail: nil
    )
}

@MainActor
final class SwitcherTestCatalog: ImmediateWindowCataloging {
    let windows: [SwitchableWindow]
    var activated: [CGWindowID] = []

    init(windows: [SwitchableWindow]) {
        self.windows = windows
    }

    func availableWindows(scope _: WindowSwitcherWindowScope) -> [SwitchableWindow] { windows }

    func activate(_ window: SwitchableWindow) throws {
        activated.append(window.windowID)
    }
}

@MainActor
final class SwitcherTestPresenter: WindowSwitcherPresenting {
    var shows: [Int] = []
    var hideCount = 0

    func show(windowCount: Int, cardSize _: WindowSwitcherCardSize) { shows.append(windowCount) }
    func hide() { hideCount += 1 }
}

@MainActor
private final class SwitcherTestThumbnails: WindowThumbnailProviding {
    func cachedThumbnails(for _: [SwitchableWindow]) -> [CGWindowID: NSImage] { [:] }

    func thumbnails(
        for _: [SwitchableWindow],
        onUpdate _: (([CGWindowID: NSImage]) -> Void)?
    ) async -> [CGWindowID: NSImage] { [:] }
}

private actor SwitcherTestConfigurationStore: ConfigurationStoring {
    func load() async throws -> KeyFlowConfiguration { .init() }
    func save(_: KeyFlowConfiguration) async throws {}
}

@MainActor
private final class SwitcherTestPermissionService: PermissionServicing {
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

@MainActor
private final class SwitcherTestLoginItemService: LoginItemServicing {
    var isEnabled = false
    func setEnabled(_ enabled: Bool) throws { isEnabled = enabled }
}

@MainActor
private final class SwitcherTestActionExecutor: ActionExecuting {
    func execute(_: ActionDefinition, screenshotStorage _: ScreenshotStorageSettings) async throws {}
    func executeContinuousVolume(_: ActionDefinition, stepCount _: Int, stepPercentage _: Int) throws {}
}

@MainActor
private final class SwitcherTestDiagnosticsExporter: DiagnosticsExporting {
    func export(_: DiagnosticsSnapshot) throws -> URL? { nil }
}

@MainActor
private final class SwitcherTestApplicationPresentation: ApplicationPresentationControlling {
    var isHiddenFromDock = false
    func prepareHiddenFromDock(_: Bool) {}
    func relaunch() throws {}
}

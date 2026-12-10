import AppKit
import Foundation
import KeyFlowCore
import SwiftUI

@testable import KeyFlowApp

/// Sizes every main-window page must lay out at: the production default and
/// the window's minimum.
enum RenderSizes {
    static let production = NSSize(width: 1_280, height: 820)
    static let minimum = NSSize(width: 860, height: 560)
    static let all = [production, minimum]
}

/// A permission service whose answers a test chooses, so views can be rendered
/// in their granted and missing states.
final class ScriptedPermissionService: PermissionServicing {
    var status: PermissionStatus

    init(
        accessibility: Bool = true,
        inputMonitoring: Bool = true,
        postEvent: Bool = true,
        screenRecording: Bool = false
    ) {
        status = PermissionStatus(
            accessibilityGranted: accessibility,
            inputMonitoringGranted: inputMonitoring,
            postEventGranted: postEvent,
            screenRecordingGranted: screenRecording
        )
    }

    func currentStatus() -> PermissionStatus { status }
    func request(_: SystemPermission) {}
    func resetRegistration(for _: SystemPermission) async throws {}
    func openSettings(for _: SystemPermission) {}
    func revealApplicationInFinder() {}
}

/// A started model with in-memory storage and no platform side effects.
@MainActor
func makeRenderModel(
    permissions: ScriptedPermissionService = ScriptedPermissionService(),
    runtime: MockRuntimeController = MockRuntimeController()
) async -> AppModel {
    let model = AppModel(
        repository: InMemoryConfigurationStore(),
        permissionService: permissions,
        loginItemService: ActionAreaLoginItemService(),
        actionExecutor: ActionAreaActionExecutor(),
        runtime: runtime,
        diagnosticsExporter: ActionAreaDiagnosticsExporter(),
        windowSwitcher: ActionAreaWindowSwitcher(),
        applicationPresentation: ActionAreaApplicationPresentation()
    )
    await model.startIfNeeded()
    return model
}

/// Hosts `view` at `size` in `appearance` and returns the laid-out fitting
/// size, which is non-zero only when the whole hierarchy evaluated.
@MainActor
func renderedFittingSize(
    of view: some View,
    size: NSSize,
    appearance: NSAppearance.Name = .aqua
) -> NSSize {
    let host = NSHostingView(rootView: view)
    host.appearance = NSAppearance(named: appearance)
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    return host.fittingSize
}

/// Every combination of the production and minimum sizes with light and dark
/// appearance.
let renderVariants: [(size: NSSize, appearance: NSAppearance.Name)] = RenderSizes.all.flatMap { size in
    [NSAppearance.Name.aqua, .darkAqua].map { (size, $0) }
}

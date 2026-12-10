import AppKit
import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

/// Renders the main-window pages that had no hosting test before the
/// interface redesign, in light and dark appearance at the production and
/// minimum window sizes, so later restyling steps start from a known baseline.
@MainActor
@Suite("Main window baseline rendering", .serialized)
struct MainWindowBaselineRenderTests {
    @Test("Permissions render with every permission granted and with access missing")
    func permissionsRender() async {
        let granted = await makeRenderModel(permissions: ScriptedPermissionService(screenRecording: true))
        let missing = await makeRenderModel(
            permissions: ScriptedPermissionService(accessibility: false, inputMonitoring: false, postEvent: false)
        )
        for model in [granted, missing] {
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: PermissionsView().environmentObject(model),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.width > 0)
                #expect(size.height > 0)
            }
        }
        #expect(!missing.accessibilityGranted)
    }

    @Test("Activity renders empty and with successful and failed results")
    func activityRenders() async {
        let empty = await makeRenderModel()
        let populated = await makeRenderModel()
        populated.appendActivity(
            ActivityRecord(
                timestamp: .now,
                mappingName: "Open Safari",
                trigger: "⌃⌥S",
                action: "Launch Application",
                outcome: .succeeded
            )
        )
        populated.appendActivity(
            ActivityRecord(
                timestamp: .now.addingTimeInterval(5),
                mappingName: "Screenshot",
                trigger: "Three-Finger Click",
                action: "Screenshot",
                outcome: .failed("The screenshot folder is unavailable.")
            )
        )
        #expect(populated.activities.count == 2)
        for model in [empty, populated] {
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: ActivityView().environmentObject(model),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.height > 0)
            }
        }
    }

    @Test("Updates render when unavailable and when ready to check")
    func updatesRender() async {
        let model = await makeRenderModel()
        let signing = UpdateSigningFixture()
        let ready = SoftwareUpdateController(
            configuration: signing.configuration(),
            preferences: EphemeralSoftwareUpdatePreferences(),
            transport: FakeUpdateTransport(manifest: .failure(UpdateTransportError.offline)),
            inspector: FakeCodeSignatureInspector(),
            makeInstaller: { _ in FakeUpdateInstaller() },
            relaunch: {}
        )
        ready.start()
        ready.stop()
        #expect(ready.state == .idle)
        for updates in [SoftwareUpdateController.unavailable("Development build."), ready] {
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: UpdatesSettingsView().environmentObject(updates).environmentObject(model),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.height > 0)
            }
        }
    }

    @Test("Sound Bar settings render with the default and a customized appearance")
    func soundBarRenders() async {
        let model = await makeRenderModel()
        for customized in [false, true] {
            if customized {
                model.updateVolumeHUDAppearance { $0.cornerRadius = 30 }
                model.setVolumeHUDPercentageAlignment(.right)
            }
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: SoundBarSettingsView().environmentObject(model),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.width > 0)
            }
        }
        #expect(model.gestureSettings.volumePreferences.percentageAlignment == .right)
    }
}

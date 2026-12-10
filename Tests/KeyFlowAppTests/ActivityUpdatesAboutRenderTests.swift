import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Activity, Updates, and About rendering", .serialized)
struct ActivityUpdatesAboutRenderTests {
    private func expectRenders(_ view: some View, model: AppModel, updates: SoftwareUpdateController) {
        for variant in renderVariants {
            let size = renderedFittingSize(
                of: view.environmentObject(model).environmentObject(updates),
                size: variant.size,
                appearance: variant.appearance
            )
            #expect(size.height > 0)
        }
    }

    @Test("Activity renders empty and with repeated and failed results")
    func activity() async {
        let model = await makeRenderModel()
        let updates = SoftwareUpdateController.unavailable("Tests.")
        expectRenders(ActivityView(), model: model, updates: updates)
        model.appendActivity(
            ActivityRecord(
                timestamp: .now, mappingName: "Mute", trigger: "Four-Finger Tap", action: "Mute",
                outcome: .succeeded, occurrenceCount: 3)
        )
        model.appendActivity(
            ActivityRecord(
                timestamp: .now, mappingName: "Screenshot", trigger: "Three-Finger Click", action: "Screenshot",
                outcome: .failed("The folder is unavailable."))
        )
        #expect(model.activities.count == 2)
        expectRenders(ActivityView(), model: model, updates: updates)
    }

    @Test("Updates and About render for an available and an unavailable updater")
    func updatesAndAbout() async {
        let model = await makeRenderModel()
        let signing = UpdateSigningFixture()
        let available = SoftwareUpdateController(
            configuration: signing.configuration(),
            preferences: EphemeralSoftwareUpdatePreferences(),
            transport: FakeUpdateTransport(manifest: .failure(UpdateTransportError.offline)),
            inspector: FakeCodeSignatureInspector(),
            makeInstaller: { _ in FakeUpdateInstaller() },
            relaunch: {}
        )
        available.start()
        available.stop()
        for updates in [available, SoftwareUpdateController.unavailable("Development build.")] {
            expectRenders(UpdatesSettingsView(), model: model, updates: updates)
            expectRenders(AboutView(), model: model, updates: updates)
            expectRenders(AboutView(showWelcomeGuide: {}), model: model, updates: updates)
        }
        #expect(available.isAvailable)
    }
}

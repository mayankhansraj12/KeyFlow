import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("What's New rendering", .serialized)
struct WhatsNewRenderTests {
    private func unseenController() async -> WhatsNewController {
        let controller = makeWhatsNewController()
        controller.start(observing: await makeRenderModel())
        return controller
    }

    private func sizes(of view: some View) -> [NSSize] {
        renderVariants.map { renderedFittingSize(of: view, size: $0.size, appearance: $0.appearance) }
    }

    @Test("The window lays out the real notes at its fixed size in light and dark")
    func window() throws {
        for version in ["0.6.0", "0.7.0"] {
            let notes = try #require(ReleaseNotesDocument(markdown: RepositoryReleaseNotes.markdown(version)))
            #expect(
                sizes(of: WhatsNewView(version: version, notes: notes, close: {}))
                    .allSatisfy { $0 == WhatsNewView.size })
            #expect(sizes(of: ReleaseNotesView(notes: notes)).allSatisfy { $0.height > 100 })
        }
    }

    @Test("The banner and menu item appear only while the notes are unseen")
    func bannerAndMenuItem() async {
        let controller = await unseenController()
        #expect(sizes(of: WhatsNewBanner(controller: controller)).allSatisfy { $0.height > 0 })
        #expect(sizes(of: WhatsNewMenuItem(controller: controller)).allSatisfy { $0.height > 0 })
        controller.markSeen()
        #expect(sizes(of: WhatsNewBanner(controller: controller)).allSatisfy { $0.height == 0 })
        #expect(sizes(of: WhatsNewMenuItem(controller: controller)).allSatisfy { $0.height == 0 })
    }

    @Test("Overview and About render with the controller")
    func pages() async {
        let model = await makeRenderModel()
        let updates = SoftwareUpdateController.unavailable("Tests.")
        let controller = await unseenController()
        for notes in [controller, makeWhatsNewController(notes: nil)] {
            let overview = OverviewView()
                .environmentObject(model).environmentObject(updates).environment(\.whatsNew, notes)
            let about = AboutView()
                .environmentObject(model).environmentObject(updates).environment(\.whatsNew, notes)
            #expect(sizes(of: overview).allSatisfy { $0.height > 0 })
            #expect(sizes(of: about).allSatisfy { $0.height > 0 })
        }
    }
}

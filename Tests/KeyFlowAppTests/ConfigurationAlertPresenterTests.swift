import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Configuration alerts in every KeyFlow window", .serialized)
struct ConfigurationAlertPresenterTests {
    private struct Fixture {
        let model: AppModel
        let surface: RecordingAlertSurface
        let presenter: ConfigurationAlertPresenter
    }

    private func makeFixture(
        store: any ConfigurationStoring = InMemoryConfigurationStore(),
        keyWindow: KeyFlowWindowRole?
    ) -> Fixture {
        let model = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            actionExecutor: ActionAreaActionExecutor(),
            runtime: MockRuntimeController(),
            diagnosticsExporter: ActionAreaDiagnosticsExporter(),
            windowSwitcher: ActionAreaWindowSwitcher(),
            applicationPresentation: ActionAreaApplicationPresentation()
        )
        let surface = RecordingAlertSurface()
        surface.keyWindowRole = keyWindow
        return Fixture(
            model: model,
            surface: surface,
            presenter: ConfigurationAlertPresenter(model: model, surface: surface)
        )
    }

    /// Lets the presenter's deferred update run.
    private func settle() async {
        for _ in 0..<5 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(20))
    }

    @Test("NF-7: an edit refused while the Sound Bar window is key is shown in that window")
    func refusalIsShownInAuxiliaryWindow() async throws {
        let fixture = makeFixture(keyWindow: .auxiliary)

        // Still loading: the edit is refused and rolled back.
        fixture.model.setVolumeHUDPercentageAlignment(.right)

        #expect(await actionAreaWaitUntil { fixture.surface.presented.count == 1 })
        let alert = try #require(fixture.surface.presented.first)
        #expect(alert.source == .error)
        #expect(alert.message.contains("still loading"))
        #expect(!alert.offersMainWindow)
        #expect(fixture.model.gestureSettings.volumePreferences.percentageAlignment == .left)

        fixture.surface.respond(.dismissed)
        #expect(fixture.model.errorMessage == nil)
        await settle()
        #expect(fixture.surface.presented.count == 1)
    }

    @Test("NF-7: becoming read-only while Gesture Studio is key is announced there, with a way to the main window")
    func readOnlyIsAnnouncedOutsideMainWindow() async throws {
        let fixture = makeFixture(store: AlertFailingLoadStore(), keyWindow: .auxiliary)

        await fixture.model.startIfNeeded()

        #expect(await actionAreaWaitUntil { fixture.surface.presented.count == 1 })
        let announcement = try #require(fixture.surface.presented.first)
        #expect(announcement.source == .banner)
        #expect(announcement.offersMainWindow)
        #expect(announcement.message.contains("could not load its configuration"))
        fixture.surface.respond(.showMainWindow)
        #expect(fixture.surface.showMainWindowCount == 1)

        fixture.model.setVolumeHUDPercentageAlignment(.right)

        #expect(await actionAreaWaitUntil { fixture.surface.presented.count == 2 })
        let refusal = try #require(fixture.surface.presented.last)
        #expect(refusal.source == .error)
        #expect(refusal.offersMainWindow)
        #expect(refusal.message == ConfigurationPersistenceError.readOnly.errorDescription)
    }

    @Test("NF-7: the main window keeps its banner instead of a duplicate alert, but still shows errors")
    func mainWindowKeepsBanner() async throws {
        let fixture = makeFixture(store: AlertFailingLoadStore(), keyWindow: .main)

        await fixture.model.startIfNeeded()
        await settle()

        #expect(fixture.model.configurationStatus != .ready)
        #expect(fixture.surface.presented.isEmpty)

        fixture.model.setVolumeHUDPercentageAlignment(.right)

        #expect(await actionAreaWaitUntil { fixture.surface.presented.count == 1 })
        let refusal = try #require(fixture.surface.presented.first)
        #expect(refusal.source == .error)
        #expect(!refusal.offersMainWindow)
    }

    @Test("NF-7: an alert raised while no KeyFlow window is key appears when one becomes key")
    func alertWaitsForKeyWindow() async throws {
        let fixture = makeFixture(keyWindow: nil)
        await fixture.model.startIfNeeded()

        fixture.model.errorMessage = "Could not save configuration: disk full"
        fixture.model.configurationNotice = "Settings were restored from backup revision 4."
        await settle()
        #expect(fixture.surface.presented.isEmpty)

        fixture.surface.keyWindowRole = .auxiliary
        fixture.presenter.keyWindowChanged()

        #expect(await actionAreaWaitUntil { fixture.surface.presented.count == 1 })
        #expect(fixture.surface.presented.first?.message == "Could not save configuration: disk full")
        fixture.surface.respond(.dismissed)
        #expect(await actionAreaWaitUntil { fixture.surface.presented.count == 2 })
        let notice = try #require(fixture.surface.presented.last)
        #expect(notice.source == .banner)
        #expect(notice.message == "Settings were restored from backup revision 4.")
        #expect(fixture.model.configurationNotice != nil)
    }
}

private actor AlertFailingLoadStore: ConfigurationStoring {
    func load() async throws -> KeyFlowConfiguration {
        throw ConfigurationStoreError.unreadableConfiguration
    }

    func save(_: KeyFlowConfiguration) async throws {}
}

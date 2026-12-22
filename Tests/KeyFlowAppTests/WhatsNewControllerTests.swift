import AppKit
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
final class InMemoryWhatsNewStore: WhatsNewStoring {
    var lastRunBuild: Int?
    var unseenBuild: Int?

    init(lastRunBuild: Int? = nil, unseenBuild: Int? = nil) {
        self.lastRunBuild = lastRunBuild
        self.unseenBuild = unseenBuild
    }
}

@MainActor
final class RecordingWhatsNewPresenter: WhatsNewPresenting {
    private(set) var presentCount = 0

    func present() { presentCount += 1 }
}

/// A controller for build 14 that never touches real preferences or windows.
@MainActor
func makeWhatsNewController(
    build: Int = 14,
    notes: ReleaseNotesDocument? = ReleaseNotesDocument(
        markdown: "## Highlights\n- **New.** A [link](https://example.com)."),
    store: InMemoryWhatsNewStore = InMemoryWhatsNewStore(lastRunBuild: 13),
    hasCompletedOnboarding: Bool = true
) -> WhatsNewController {
    WhatsNewController(
        version: "0.7.0",
        build: build,
        notes: notes,
        store: store,
        onboardingState: InMemoryOnboardingState(hasCompleted: hasCompletedOnboarding)
    )
}

@MainActor
@Suite("What's New after an update", .serialized)
struct WhatsNewControllerTests {
    private func existingModel() async -> AppModel {
        let model = await makeRenderModel()
        model.addKeyboardMapping()
        return model
    }

    @Test("An update offers the notes until they are opened, and nothing opens by itself")
    func updateThenOpen() async {
        let model = await existingModel()
        let store = InMemoryWhatsNewStore(lastRunBuild: 13)
        let controller = makeWhatsNewController(store: store)
        let presenter = RecordingWhatsNewPresenter()
        controller.presenter = presenter
        #expect(controller.menuItemTitle == nil)

        controller.start(observing: model)
        #expect(controller.isUnseen)
        #expect(controller.menuItemTitle == "What's New in KeyFlow 0.7.0…")
        #expect(store.lastRunBuild == 14)
        #expect(presenter.presentCount == 0)

        controller.show()
        #expect(presenter.presentCount == 1)
        #expect(!controller.isUnseen)
        #expect(controller.menuItemTitle == nil)

        let relaunched = makeWhatsNewController(store: store)
        relaunched.start(observing: model)
        #expect(!relaunched.isUnseen)
    }

    @Test("Unseen notes survive relaunches, and dismissing them is remembered")
    func unseenAcrossRelaunches() async {
        let model = await existingModel()
        let store = InMemoryWhatsNewStore(lastRunBuild: 13)
        for _ in 0..<3 {
            let controller = makeWhatsNewController(store: store)
            controller.start(observing: model)
            #expect(controller.isUnseen)
        }
        let last = makeWhatsNewController(store: store)
        last.start(observing: model)
        last.markSeen()
        #expect(!last.isUnseen)
        let relaunched = makeWhatsNewController(store: store)
        relaunched.start(observing: model)
        #expect(!relaunched.isUnseen)
    }

    @Test("Upgrading from a version that recorded nothing shows the notes, with or without a finished guide")
    func firstRecordedLaunchOfExistingInstallation() async {
        let untouched = await makeRenderModel()
        for (model, hasCompleted) in [(await existingModel(), false), (untouched, true)] {
            let store = InMemoryWhatsNewStore()
            let controller = makeWhatsNewController(store: store, hasCompletedOnboarding: hasCompleted)
            controller.start(observing: model)
            #expect(controller.isUnseen)
            #expect(store.lastRunBuild == 14)
        }
    }

    @Test("Whenever the welcome guide is due, the build is only recorded")
    func newInstallation() async {
        let model = await makeRenderModel()
        for store in [InMemoryWhatsNewStore(), InMemoryWhatsNewStore(lastRunBuild: 14, unseenBuild: 14)] {
            #expect(OnboardingPolicy.decision(for: model, hasCompleted: false) == .present)
            let controller = makeWhatsNewController(store: store, hasCompletedOnboarding: false)
            controller.start(observing: model)
            #expect(!controller.isUnseen)
            #expect(store.lastRunBuild == 14)
            #expect(store.unseenBuild == nil)
        }
    }

    @Test("A downgrade only records its build and forgets the newer build's notes")
    func downgrade() async {
        let model = await existingModel()
        let store = InMemoryWhatsNewStore(lastRunBuild: 15, unseenBuild: 15)
        let controller = makeWhatsNewController(store: store)
        controller.start(observing: model)
        #expect(!controller.isUnseen)
        #expect(store.lastRunBuild == 14)
        #expect(store.unseenBuild == nil)
    }

    @Test("Without bundled notes nothing is offered and nothing opens")
    func missingNotes() async {
        let model = await existingModel()
        let store = InMemoryWhatsNewStore(lastRunBuild: 13)
        let controller = makeWhatsNewController(notes: nil, store: store)
        let presenter = RecordingWhatsNewPresenter()
        controller.presenter = presenter
        controller.start(observing: model)
        controller.show()
        #expect(!controller.isUnseen)
        #expect(presenter.presentCount == 0)
        #expect(store.lastRunBuild == 14)
    }

    @Test("A copy without a build number records nothing")
    func missingBuildNumber() async {
        let store = InMemoryWhatsNewStore()
        let controller = makeWhatsNewController(build: 0, store: store)
        controller.start(observing: await existingModel())
        #expect(!controller.isUnseen)
        #expect(store.lastRunBuild == nil)
    }

    @Test("While the configuration can't tell new from existing, nothing is recorded; recovering it decides")
    func waitsForConfiguration() async throws {
        let model = makePersistenceModel(
            store: ScriptedConfigurationStore(loadError: ConfigurationMigrationError.unsupportedSchema(99)))
        let store = InMemoryWhatsNewStore()
        let controller = makeWhatsNewController(store: store, hasCompletedOnboarding: false)
        controller.start(observing: model)
        await model.startIfNeeded()
        controller.start(observing: model)
        #expect(!controller.isUnseen)
        #expect(store.lastRunBuild == nil)

        await model.resetConfigurationToDefaults()
        #expect(OnboardingPolicy.decision(for: model, hasCompleted: false) == .markCompleted)
        try await waitUntil { controller.isUnseen }
        #expect(store.lastRunBuild == 14)
    }

    @Test("The last build and the unseen build persist in the app's own defaults")
    func persistence() throws {
        let suite = "app.keyflow.tests.whats-new.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsWhatsNewStore(defaults: defaults)
        #expect(store.lastRunBuild == nil)
        #expect(store.unseenBuild == nil)
        store.lastRunBuild = 14
        store.unseenBuild = 14
        #expect(UserDefaultsWhatsNewStore(defaults: defaults).lastRunBuild == 14)
        #expect(UserDefaultsWhatsNewStore(defaults: defaults).unseenBuild == 14)
        store.unseenBuild = nil
        #expect(UserDefaultsWhatsNewStore(defaults: defaults).unseenBuild == nil)
        #expect(defaults.object(forKey: UserDefaultsWhatsNewStore.unseenBuildKey) == nil)
    }

    @Test("Launch records the build once input has started; a duplicate copy records nothing")
    func launchWiring() async {
        let location = TemporaryInstanceLock()
        defer { location.remove() }
        let lock = location.makeLock()
        let store = InMemoryWhatsNewStore(lastRunBuild: 13)
        let whatsNew = makeWhatsNewController(store: store)
        let delegate = KeyFlowApplicationDelegate(
            model: makePersistenceModel(store: InMemoryConfigurationStore()),
            instanceLock: lock,
            duplicateInstanceHandler: RecordingDuplicateInstanceHandler(),
            whatsNew: whatsNew
        )
        let launch = Notification(name: NSApplication.didFinishLaunchingNotification)
        delegate.applicationDidFinishLaunching(launch)
        await delegate.startupTask?.value
        #expect(whatsNew.isUnseen)
        #expect(whatsNew.presenter != nil)
        #expect(store.lastRunBuild == 14)

        let duplicateStore = InMemoryWhatsNewStore(lastRunBuild: 13)
        let duplicate = KeyFlowApplicationDelegate(
            model: makePersistenceModel(store: InMemoryConfigurationStore()),
            instanceLock: location.makeLock(),
            duplicateInstanceHandler: RecordingDuplicateInstanceHandler(),
            instanceLockGracePeriod: .milliseconds(50),
            whatsNew: makeWhatsNewController(store: duplicateStore)
        )
        duplicate.applicationDidFinishLaunching(launch)
        await duplicate.startupTask?.value
        #expect(duplicate.isDuplicateInstance)
        #expect(duplicateStore.lastRunBuild == 13)
        lock.release()
    }
}

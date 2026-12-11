import AppKit
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Application launch lifecycle", .serialized)
@MainActor
struct ApplicationLaunchLifecycleTests {
    @Test("Application launch starts runtime without opening the main window")
    func headlessLaunchStartsRuntime() async throws {
        let runtime = MockRuntimeController()
        let mapping = Mapping(
            name: "Login mapping",
            isEnabled: true,
            action: ActionDefinition(kind: .launchApplication, value: "com.apple.finder")
        )
        let model = AppModel(
            repository: LaunchConfigurationStore(
                configuration: KeyFlowConfiguration(revision: 9, mappings: [mapping])
            ),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        let instanceLock = TemporaryInstanceLock()
        defer { instanceLock.remove() }
        let delegate = KeyFlowApplicationDelegate(
            model: model,
            instanceLock: instanceLock.makeLock(),
            duplicateInstanceHandler: RecordingDuplicateInstanceHandler()
        )

        delegate.applicationDidFinishLaunching(
            Notification(name: NSApplication.didFinishLaunchingNotification)
        )
        await delegate.startupTask?.value

        #expect(runtime.startCount == 1)
        #expect(runtime.snapshots.last?.revision == 9)
        #expect(runtime.snapshots.last?.keyboardMappings.map(\.id) == [mapping.id])
    }

    @Test("Repeated lifecycle delivery cannot start duplicate input engines")
    func startupIsIdempotent() async {
        let runtime = MockRuntimeController()
        let model = AppModel(
            repository: LaunchConfigurationStore(configuration: .init()),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        let instanceLock = TemporaryInstanceLock()
        defer { instanceLock.remove() }
        let delegate = KeyFlowApplicationDelegate(
            model: model,
            instanceLock: instanceLock.makeLock(),
            duplicateInstanceHandler: RecordingDuplicateInstanceHandler()
        )
        let notification = Notification(name: NSApplication.didFinishLaunchingNotification)

        delegate.applicationDidFinishLaunching(notification)
        delegate.applicationDidFinishLaunching(notification)
        await delegate.startupTask?.value
        await model.startIfNeeded()

        #expect(runtime.startCount == 1)
        #expect(runtime.snapshots.count == 1)
    }
}

private actor LaunchConfigurationStore: ConfigurationStoring {
    private let configuration: KeyFlowConfiguration

    init(configuration: KeyFlowConfiguration) {
        self.configuration = configuration
    }

    func load() async throws -> KeyFlowConfiguration { configuration }
    func save(_: KeyFlowConfiguration) async throws {}
}

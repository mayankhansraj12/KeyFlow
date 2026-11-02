import AppKit
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

/// Every lock here lives in a temporary folder; the real lock beside the
/// user's configuration is never opened.
@MainActor
@Suite("Single running instance", .serialized)
struct SingleInstanceLaunchTests {
    private func makeModel(runtime: MockRuntimeController) -> AppModel {
        AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            actionExecutor: ActionAreaActionExecutor(),
            runtime: runtime,
            diagnosticsExporter: ActionAreaDiagnosticsExporter(),
            windowSwitcher: ActionAreaWindowSwitcher(),
            applicationPresentation: ActionAreaApplicationPresentation()
        )
    }

    private func launch(_ delegate: KeyFlowApplicationDelegate) async {
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        await delegate.startupTask?.value
    }

    @Test("CF-11: a second copy cannot take the instance lock and learns which process holds it")
    func lockIsExclusiveAndRecordsItsOwner() throws {
        let location = TemporaryInstanceLock()
        defer { location.remove() }
        let running = location.makeLock()
        let second = location.makeLock()

        #expect(running.tryAcquire() == .acquired)
        #expect(second.tryAcquire() == .heldByAnotherProcess(processIdentifier: getpid()))
        #expect(!second.isHeld)
        let record = try String(contentsOf: location.url, encoding: .utf8)
        #expect(record.trimmingCharacters(in: .whitespacesAndNewlines) == String(getpid()))

        running.release()
        #expect(second.tryAcquire() == .acquired)
        #expect(second.isHeld)
        second.release()
    }

    @Test("CF-11: a duplicate launch starts no input engine and hands over to the running copy")
    func duplicateLaunchDoesNotStartInput() async {
        let location = TemporaryInstanceLock()
        defer { location.remove() }
        let running = location.makeLock()
        defer { running.release() }
        #expect(running.tryAcquire() == .acquired)
        let runtime = MockRuntimeController()
        let model = makeModel(runtime: runtime)
        let handler = RecordingDuplicateInstanceHandler()
        let delegate = KeyFlowApplicationDelegate(
            model: model,
            instanceLock: location.makeLock(),
            duplicateInstanceHandler: handler,
            instanceLockGracePeriod: .milliseconds(200)
        )

        await launch(delegate)

        #expect(delegate.isDuplicateInstance)
        #expect(handler.launches == [getpid()])
        #expect(runtime.startCount == 0)
        #expect(runtime.snapshots.isEmpty)
        #expect(model.configurationStatus == .loading)
    }

    @Test("CF-11: a relaunched copy waits for the previous copy to exit, then starts normally")
    func relaunchWaitsForPreviousCopy() async {
        let location = TemporaryInstanceLock()
        defer { location.remove() }
        let previous = location.makeLock()
        #expect(previous.tryAcquire() == .acquired)
        let runtime = MockRuntimeController()
        let handler = RecordingDuplicateInstanceHandler()
        let lock = location.makeLock()
        let delegate = KeyFlowApplicationDelegate(
            model: makeModel(runtime: runtime),
            instanceLock: lock,
            duplicateInstanceHandler: handler,
            instanceLockGracePeriod: .seconds(10)
        )
        let exit = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            previous.release()
        }

        await launch(delegate)
        await exit.value

        #expect(!delegate.isDuplicateInstance)
        #expect(handler.launches.isEmpty)
        #expect(runtime.startCount == 1)
        #expect(lock.isHeld)
        lock.release()
    }

    @Test("CF-11: an unusable lock location never stops KeyFlow from starting")
    func unavailableLockDoesNotBlockStartup() async {
        let runtime = MockRuntimeController()
        let handler = RecordingDuplicateInstanceHandler()
        let lock = SingleInstanceLock(url: URL(fileURLWithPath: "/dev/null/KeyFlow/.instance.lock"))
        let delegate = KeyFlowApplicationDelegate(
            model: makeModel(runtime: runtime),
            instanceLock: lock,
            duplicateInstanceHandler: handler,
            instanceLockGracePeriod: .milliseconds(200)
        )

        await launch(delegate)

        #expect(lock.tryAcquire() == .unavailable(errno: EIO))
        #expect(handler.launches.isEmpty)
        #expect(runtime.startCount == 1)
    }

    @Test("CF-11: the lock file sits beside the configuration file")
    func defaultLockLocation() {
        let configurationDirectory = ConfigurationRepository.defaultFileURL().deletingLastPathComponent()

        #expect(SingleInstanceLock.defaultURL() == configurationDirectory.appendingPathComponent(".instance.lock"))
        #expect(KeyFlowApplicationDelegate.instanceLockGracePeriod >= .seconds(3))
    }

    @Test("CF-11: only a running copy with this bundle identifier is brought forward")
    func onlyMatchingCopiesAreActivated() {
        let current = ProcessInfo.processInfo.processIdentifier

        #expect(SystemDuplicateInstanceHandler.runningCopy(heldBy: current, bundleIdentifier: "app.keyflow") == nil)
        #expect(SystemDuplicateInstanceHandler.runningCopy(heldBy: current, bundleIdentifier: nil) == nil)
        #expect(
            SystemDuplicateInstanceHandler.runningCopy(
                heldBy: nil,
                bundleIdentifier: "app.keyflow.tests.\(UUID().uuidString)"
            ) == nil
        )
        #expect(SystemDuplicateInstanceHandler.explanation(runningCopyIsKnown: false).contains("development build"))
    }
}

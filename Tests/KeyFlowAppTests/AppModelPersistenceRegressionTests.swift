import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Application configuration persistence", .serialized)
@MainActor
struct AppModelPersistenceRegressionTests {
    @Test("A configuration recovered from a backup is reported to the user")
    func recoveryIsReported() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("configuration.json")
        let writer = ConfigurationRepository(fileURL: fileURL, minimumBackupInterval: 0)
        try await writer.save(.init(revision: 1, mappings: [Mapping(name: "Backed up")]))
        try await writer.save(.init(revision: 2, mappings: [Mapping(name: "Damaged")]))
        try Data("damaged".utf8).write(to: fileURL)
        let model = makePersistenceModel(store: ConfigurationRepository(fileURL: fileURL))

        await model.startIfNeeded()

        #expect(model.configurationStatus == .ready)
        #expect(model.mappings.map(\.name) == ["Backed up"])
        let notice = try #require(model.configurationNotice)
        #expect(notice.contains("restored from a backup"))
        #expect(notice.contains("configuration.corrupt-"))
    }

    @Test("A failed load is read-only: edits and Studio or calibration saves are refused")
    func failedLoadIsReadOnly() async throws {
        let store = ScriptedConfigurationStore(loadError: ConfigurationMigrationError.unsupportedSchema(99))
        let runtime = MockRuntimeController()
        let model = makePersistenceModel(store: store, runtime: runtime)

        await model.startIfNeeded()

        guard case .readOnly(.loadFailed) = model.configurationStatus else {
            Issue.record("Expected a read-only state after a failed load")
            return
        }
        #expect(runtime.startCount == 1)

        model.setMenuBarIconStyle(.pointer)
        await model.flushPendingConfigurationSave()
        #expect(model.applicationPreferences.menuBarIconStyle == .touch)
        #expect(model.revision == 0)
        #expect(model.errorMessage == ConfigurationPersistenceError.readOnly.errorDescription)

        await #expect(throws: ConfigurationPersistenceError.readOnly) {
            try await model.persistCustomGestures([], expectedRevision: 0)
        }
        await #expect(throws: ConfigurationPersistenceError.readOnly) {
            try await model.persistGestureCalibration(.productionDefaults)
        }
        #expect(await store.saves.isEmpty)

        await model.resetConfigurationToDefaults()

        #expect(model.configurationStatus == .ready)
        #expect(await store.saves.map(\.revision) == [1])
        model.setMenuBarIconStyle(.pointer)
        await model.flushPendingConfigurationSave()
        #expect(await store.saves.last?.applicationPreferences.menuBarIconStyle == .pointer)
    }

    @Test("Restoring the newest backup leaves the read-only state and keeps the unreadable file")
    func restoreLeavesReadOnly() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("configuration.json")
        let writer = ConfigurationRepository(fileURL: fileURL, minimumBackupInterval: 0)
        try await writer.save(.init(revision: 1, mappings: [Mapping(name: "From backup")]))
        try await writer.save(.init(revision: 2))
        try Data("{\"schemaVersion\":99,\"revision\":5,\"mappings\":[]}".utf8).write(to: fileURL)
        let model = makePersistenceModel(store: ConfigurationRepository(fileURL: fileURL))
        await model.startIfNeeded()
        #expect(model.configurationStatus != .ready)

        await model.restoreNewestConfigurationBackup()

        #expect(model.configurationStatus == .ready)
        #expect(model.mappings.map(\.name) == ["From backup"])
        #expect(model.configurationNotice?.contains("restored from backup revision 1") == true)
        let kept = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("configuration.replaced-") }
        #expect(kept.count == 1)
    }

    @Test("Unavailable stored items are reported and kept")
    func unavailableItemsAreReported() async throws {
        let configuration = try ConfigurationMigrator.decode(
            Data(
                """
                {"schemaVersion":24,"revision":2,"mappings":[],
                 "gestureSettings":{"customGestures":[{"notADefinition":true}]}}
                """.utf8
            ),
            using: JSONDecoder()
        )
        let store = ScriptedConfigurationStore(configuration: configuration)
        let model = makePersistenceModel(store: store)

        await model.startIfNeeded()
        model.setMenuBarIconStyle(.pointer)
        await model.flushPendingConfigurationSave()

        #expect(model.configurationNotice?.contains("1 saved item could not be loaded") == true)
        #expect(await store.saves.last?.gestureSettings.unavailableItemCount == 1)
    }

    @Test("Edits made while the configuration loads are refused with a message")
    func editsDuringLoadAreRefused() async throws {
        let loaded = KeyFlowConfiguration(revision: 7, mappings: [Mapping(name: "Stored")])
        let store = ScriptedConfigurationStore(configuration: loaded, holdsLoad: true)
        let model = makePersistenceModel(store: store)
        let startup = Task { await model.startIfNeeded() }
        try await waitUntil { await store.isLoadWaiting }
        #expect(model.configurationStatus == .loading)
        #expect(!model.isConfigurationEditable)

        model.setMenuBarIconStyle(.pointer)

        #expect(model.errorMessage?.contains("still loading") == true)
        #expect(model.applicationPreferences.menuBarIconStyle == .touch)
        await store.releaseLoad()
        await startup.value
        #expect(model.configurationStatus == .ready)
        #expect(model.revision == 7)
        #expect(await store.saves.isEmpty)
    }

    @Test("A revision written by another process makes the model read-only until reloaded")
    func externalChangeRequiresReload() async throws {
        let store = ScriptedConfigurationStore(configuration: KeyFlowConfiguration(revision: 3))
        let model = makePersistenceModel(store: store)
        await model.startIfNeeded()
        await store.setSaveError(ConfigurationStoreError.changedByAnotherProcess(storedRevision: 9))

        model.setMenuBarIconStyle(.pointer)
        await model.flushPendingConfigurationSave()

        #expect(model.configurationStatus == .readOnly(.changedByAnotherProcess))
        await store.setSaveError(nil)
        await store.setConfiguration(KeyFlowConfiguration(revision: 9, mappings: [Mapping(name: "Other")]))
        await model.reloadConfiguration()
        #expect(model.configurationStatus == .ready)
        #expect(model.revision == 9)
        #expect(model.mappings.map(\.name) == ["Other"])
        #expect(await store.saves.isEmpty)
    }

    @Test("The Dock mirror is written only after the configuration containing it is saved")
    func dockMirrorFollowsSuccessfulSaves() async throws {
        let store = ScriptedConfigurationStore(configuration: KeyFlowConfiguration())
        let presentation = RecordingApplicationPresentation()
        let model = makePersistenceModel(store: store, presentation: presentation)
        await model.startIfNeeded()
        await store.setSaveError(CocoaError(.fileWriteOutOfSpace))

        model.setHiddenFromDock(true)
        await model.flushPendingConfigurationSave()

        #expect(presentation.preparedValues == [false])
        #expect(model.errorMessage != nil)
        await store.setSaveError(nil)
        model.setHiddenFromDock(true)
        await model.flushPendingConfigurationSave()
        #expect(presentation.preparedValues == [false, true])
    }

    @Test("A failed load leaves the Dock mirror alone and shows the presentation in effect")
    func failedLoadResyncsDockState() async {
        let presentation = RecordingApplicationPresentation()
        presentation.isHiddenFromDock = true
        let model = makePersistenceModel(
            store: ScriptedConfigurationStore(loadError: ConfigurationStoreError.unreadableConfiguration),
            presentation: presentation
        )

        await model.startIfNeeded()

        #expect(presentation.preparedValues.isEmpty)
        #expect(model.applicationPreferences.hideFromDock)
        #expect(!model.dockVisibilityRequiresRelaunch)
    }

    @Test("Diagnostics report the stored schema and the last load and save outcomes")
    func diagnosticsDescribeStorageState() async {
        let report = ConfigurationLoadReport(
            configuration: KeyFlowConfiguration(revision: 4),
            storedSchemaVersion: 17,
            recovery: ConfigurationRecovery(reason: .missingPrimary, restoredRevision: 4)
        )
        let store = ScriptedConfigurationStore(report: report)
        let model = makePersistenceModel(store: store)
        await model.startIfNeeded()
        model.setMenuBarIconStyle(.pointer)
        await model.flushPendingConfigurationSave()

        let state = model.configurationStateDiagnostics

        #expect(state.storedSchema == 17)
        #expect(state.load == "migrated from schema 17")
        #expect(state.recovery == "restored revision 4 (missingPrimary)")
        #expect(state.lastSave == "succeeded")
        #expect(state.editing == "ready")
        let text = DiagnosticsReportBuilder.build(diagnosticsSnapshot(state: state))
        #expect(text.contains("Stored schema at load: 17"))
        #expect(text.contains("Supported schema: \(KeyFlowConfiguration.currentSchemaVersion)"))
        #expect(text.contains("Last save: succeeded"))
        #expect(text.contains("Keyboard tap resets this session: 0"))
    }

    private func diagnosticsSnapshot(state: ConfigurationStateDiagnostics) -> DiagnosticsSnapshot {
        DiagnosticsSnapshot(
            appVersion: "1.0",
            appBuild: "1",
            configurationSchema: KeyFlowConfiguration.currentSchemaVersion,
            configurationRevision: 5,
            mappingCount: 0,
            enabledMappingCount: 0,
            keyboardStatus: "running",
            multitouchStatus: "running",
            calibrationAlgorithmVersion: nil,
            calibrationQuality: nil,
            calibrationAcceptedTrialCount: nil,
            normalGestureMetrics: .zero,
            accessibilityGranted: true,
            inputMonitoringGranted: true,
            postEventGranted: true,
            screenRecordingGranted: true,
            configurationState: state
        )
    }
}

@MainActor
func makePersistenceModel(
    store: any ConfigurationStoring,
    runtime: MockRuntimeController = MockRuntimeController(),
    presentation: RecordingApplicationPresentation = RecordingApplicationPresentation(),
    saveDelay: Duration? = nil
) -> AppModel {
    AppModel(
        repository: store,
        permissionService: ActionAreaPermissionService(),
        loginItemService: ActionAreaLoginItemService(),
        runtime: runtime,
        applicationPresentation: presentation,
        configurationSaveDelay: saveDelay
    )
}

/// Polls `condition` until it holds, failing the test after `timeout`. It
/// returns as soon as the condition holds; the generous default only matters
/// on a heavily loaded machine such as a shared CI runner under a sanitizer,
/// and matches the ten-second ceiling of the suites' private helpers.
@MainActor
func waitUntil(
    timeout: Duration = .seconds(10),
    _ condition: () async -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while !(await condition()) {
        guard ContinuousClock.now < deadline else {
            Issue.record("Condition was not satisfied before the test deadline")
            return
        }
        try await Task.sleep(for: .milliseconds(5))
    }
}

@MainActor
final class RecordingApplicationPresentation: ApplicationPresentationControlling {
    var isHiddenFromDock = false
    private(set) var preparedValues: [Bool] = []
    private(set) var relaunchCount = 0

    func prepareHiddenFromDock(_ hidden: Bool) { preparedValues.append(hidden) }
    func relaunch() throws { relaunchCount += 1 }
}

/// A configuration store whose load and save outcomes each test scripts.
actor ScriptedConfigurationStore: ConfigurationStoring {
    private var loadResult: Result<ConfigurationLoadReport, any Error>
    private var saveError: (any Error)?
    private var holdsLoad: Bool
    private var loadContinuation: CheckedContinuation<Void, Never>?
    private var saveContinuation: CheckedContinuation<Void, Never>?
    private var holdsSaves = false
    private(set) var saves: [KeyFlowConfiguration] = []

    init(configuration: KeyFlowConfiguration = KeyFlowConfiguration(), holdsLoad: Bool = false) {
        loadResult = .success(ConfigurationLoadReport(configuration: configuration))
        self.holdsLoad = holdsLoad
    }

    init(report: ConfigurationLoadReport) {
        loadResult = .success(report)
        holdsLoad = false
    }

    init(loadError: any Error) {
        loadResult = .failure(loadError)
        holdsLoad = false
    }

    var isLoadWaiting: Bool { loadContinuation != nil }
    var isSaveWaiting: Bool { saveContinuation != nil }

    func load() async throws -> KeyFlowConfiguration { try await loadReport().configuration }

    func loadReport() async throws -> ConfigurationLoadReport {
        if holdsLoad {
            await withCheckedContinuation { loadContinuation = $0 }
        }
        return try loadResult.get()
    }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        if holdsSaves {
            await withCheckedContinuation { saveContinuation = $0 }
        }
        if let saveError { throw saveError }
        saves.append(configuration)
    }

    func releaseLoad() {
        holdsLoad = false
        loadContinuation?.resume()
        loadContinuation = nil
    }

    func holdSaves(_ holds: Bool) {
        holdsSaves = holds
        if !holds {
            saveContinuation?.resume()
            saveContinuation = nil
        }
    }

    func setSaveError(_ error: (any Error)?) { saveError = error }

    func setConfiguration(_ configuration: KeyFlowConfiguration) {
        loadResult = .success(ConfigurationLoadReport(configuration: configuration))
    }
}

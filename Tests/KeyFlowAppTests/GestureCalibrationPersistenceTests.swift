import AppKit
import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

@Suite("Gesture calibration persistence", .serialized)
@MainActor
struct GestureCalibrationPersistenceTests {
    @Test("A profile is published only after its atomic save succeeds")
    func successfulPersistence() async throws {
        let store = CalibrationConfigurationStore()
        let runtime = MockRuntimeController()
        let model = makeModel(store: store, runtime: runtime)
        let candidate = candidateFixture()

        try await model.persistGestureCalibration(.candidate(candidate))

        let profile = try #require(model.gestureSettings.calibrationProfile)
        let saves = await store.savedConfigurations()
        #expect(profile.thresholds == candidate.thresholds)
        #expect(profile.quality == candidate.quality)
        #expect(profile.completedTrialKinds == candidate.completedTrialKinds)
        #expect(model.revision == 1)
        #expect(saves.count == 1)
        #expect(saves.first?.gestureSettings.calibrationProfile == profile)
        #expect(runtime.snapshots.last?.gestureRecognitionThresholds == candidate.thresholds)
    }

    @Test("A failed save leaves defaults, revision, and runtime untouched")
    func failedPersistenceRollsBack() async {
        let store = CalibrationConfigurationStore(shouldFail: true)
        let runtime = MockRuntimeController()
        let model = makeModel(store: store, runtime: runtime)

        do {
            try await model.persistGestureCalibration(.candidate(candidateFixture()))
            Issue.record("Expected calibration persistence to fail")
        } catch {
            #expect(error is CalibrationStoreError)
        }

        #expect(model.gestureSettings.calibrationProfile == nil)
        #expect(model.revision == 0)
        #expect(runtime.snapshots.isEmpty)
    }

    @Test("Use Defaults removes the profile and republishes exact production thresholds")
    func restoreDefaults() async throws {
        let store = CalibrationConfigurationStore()
        let runtime = MockRuntimeController()
        let model = makeModel(store: store, runtime: runtime)
        try await model.persistGestureCalibration(.candidate(candidateFixture()))

        try await model.persistGestureCalibration(.productionDefaults)

        #expect(model.gestureSettings.calibrationProfile == nil)
        #expect(model.revision == 2)
        #expect(runtime.snapshots.last?.gestureRecognitionThresholds == .productionDefault)
    }

    private func makeModel(
        store: CalibrationConfigurationStore,
        runtime: MockRuntimeController
    ) -> AppModel {
        AppModel(
            repository: store,
            permissionService: CalibrationPermissionService(),
            loginItemService: CalibrationLoginItemService(),
            actionExecutor: CalibrationActionExecutor(),
            runtime: runtime,
            diagnosticsExporter: CalibrationDiagnosticsExporter(),
            windowSwitcher: CalibrationWindowSwitcher(),
            applicationPresentation: CalibrationApplicationPresentation()
        )
    }

    private func candidateFixture() -> GestureCalibrationCandidate {
        let summary = GestureCalibrationReplaySummary(
            evaluatedTrialCount: 18,
            intentionalTrialCount: 12,
            acceptedIntentionalTrialCount: 12,
            negativeControlCount: 6,
            falsePositiveCount: 0,
            wrongDirectionCount: 0,
            wrongAxisCount: 0,
            duplicateTerminalEventCount: 0,
            eventOverflowCount: 0,
            cancellationCount: 0,
            rejectedIntentionalTrialCount: 0,
            commits: [.init(axis: .vertical, latency: 0.04, travel: 0.007)]
        )
        return GestureCalibrationCandidate(
            thresholds: GestureRecognitionThresholds(
                horizontalActivationDistance: 0.012,
                verticalActivationDistance: 0.009,
                axisDominanceRatio: 1.4
            ),
            quality: .good,
            comparison: .init(productionDefault: summary, candidate: summary),
            acceptedTrialCount: 18,
            completedTrialKinds: GestureCalibrationTrialKind.allCases
        )
    }
}

private enum CalibrationStoreError: Error {
    case failed
}

private actor CalibrationConfigurationStore: ConfigurationStoring {
    private let shouldFail: Bool
    private var saves: [KeyFlowConfiguration] = []

    init(shouldFail: Bool = false) {
        self.shouldFail = shouldFail
    }

    func load() async throws -> KeyFlowConfiguration { .init() }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        if shouldFail { throw CalibrationStoreError.failed }
        saves.append(configuration)
    }

    func savedConfigurations() -> [KeyFlowConfiguration] { saves }
}

@MainActor
private final class CalibrationPermissionService: PermissionServicing {
    func currentStatus() -> PermissionStatus {
        .init(
            accessibilityGranted: true,
            inputMonitoringGranted: true,
            postEventGranted: true,
            screenRecordingGranted: true
        )
    }

    func request(_: SystemPermission) {}
    func resetRegistration(for _: SystemPermission) async throws {}
    func openSettings(for _: SystemPermission) {}
    func revealApplicationInFinder() {}
}

@MainActor
private final class CalibrationLoginItemService: LoginItemServicing {
    var isEnabled = false
    func setEnabled(_ enabled: Bool) throws { isEnabled = enabled }
}

@MainActor
private final class CalibrationActionExecutor: ActionExecuting {
    func execute(_: ActionDefinition, screenshotStorage _: ScreenshotStorageSettings) async throws {}
    func executeContinuousVolume(_: ActionDefinition, stepCount _: Int, stepPercentage _: Int) throws {}
}

@MainActor
private final class CalibrationDiagnosticsExporter: DiagnosticsExporting {
    func export(_: DiagnosticsSnapshot) throws -> URL? { nil }
}

@MainActor
private final class CalibrationWindowSwitcher: WindowSwitching {
    func setEnabled(_: Bool) {}
    func update(preferences _: WindowSwitcherPreferences) {}
    func begin(translationX _: Double, translationY _: Double) throws -> WindowSwitcherSession { .init() }
    func update(_: WindowSwitcherSession, translationX _: Double, translationY _: Double) {}
    func finish(_: WindowSwitcherSession, translationX _: Double, translationY _: Double) throws -> Bool { false }
    func cancel(_: WindowSwitcherSession) {}
}

@MainActor
private final class CalibrationApplicationPresentation: ApplicationPresentationControlling {
    var isHiddenFromDock = false
    func prepareHiddenFromDock(_: Bool) {}
    func relaunch() throws {}
}

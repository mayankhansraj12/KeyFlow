import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@Suite("Compound gesture builder", .serialized)
@MainActor
struct CompoundGestureBuilderModelTests {
    @Test("A sequence requires five matches and three near misses before atomic save")
    func qualificationAndSave() async throws {
        let hold = source(
            name: "Hold",
            primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03)
        )
        let move = source(
            name: "Move Right",
            primitive: .translation(
                direction: .right,
                activationDistance: 0.06,
                minimumDirectionalAlignment: 0.86
            )
        )
        let (model, appModel, runtime) = await makeModel(sources: [hold, move])
        model.selectSource(hold.id, at: 0)
        model.selectSource(move.id, at: 1)
        model.compose()
        #expect(model.stage == .qualifying)
        #expect(model.draft?.stages.count == 2)

        model.start(maximumFramesPerSecond: 60)
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        for attempt in 0..<5 {
            model.armNextTest()
            performSequence(
                runtime: runtime,
                projector: &projector,
                start: Double(attempt + 1),
                translationX: 0.1
            )
        }
        #expect(model.positivePassCount == 5)
        #expect(model.nextExpectation == .shouldNotMatch)

        for attempt in 0..<3 {
            model.armNextTest()
            performSequence(
                runtime: runtime,
                projector: &projector,
                start: Double(attempt + 10),
                translationX: -0.1
            )
        }
        #expect(model.stage == .qualified)
        #expect(model.qualifiedDefinition?.qualification.testedSampleCount == 8)
        #expect(appModel.activities.isEmpty)

        await model.saveQualifiedDefinition(enabled: false)
        #expect(model.stage == .saved)
        #expect(model.attempts.isEmpty)
        #expect(appModel.gestureSettings.customGestures.count == 3)
        #expect(appModel.activities.isEmpty)
        model.stop()
    }

    @Test("Impossible stage orders are excluded and failed proof is fail closed")
    func eligibilityAndFailure() async {
        let tap = source(name: "Tap", primitive: .tap(maximumMovement: 0.03))
        let hold = source(
            name: "Hold",
            primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03)
        )
        let move = source(
            name: "Move Right",
            primitive: .translation(
                direction: .right,
                activationDistance: 0.06,
                minimumDirectionalAlignment: 0.86
            )
        )
        let (model, appModel, runtime) = await makeModel(sources: [tap, hold, move])

        #expect(!model.sourceOptions(for: 0).contains { $0.id == tap.id })
        #expect(model.sourceOptions(for: 0).contains { $0.id == hold.id })
        #expect(!model.sourceOptions(for: 1).contains { $0.id == tap.id })
        #expect(!model.sourceOptions(for: 1).contains { $0.id == hold.id })

        model.selectSource(hold.id, at: 0)
        model.selectSource(move.id, at: 1)
        model.compose()
        model.start(maximumFramesPerSecond: 60)
        guard let sessionID = runtime.lastInspectionSessionID else {
            Issue.record("Expected an exclusive inspection session")
            return
        }
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        model.armNextTest()
        performSequence(
            runtime: runtime,
            projector: &projector,
            start: 1,
            translationX: -0.1
        )

        #expect(model.stage == .needsRefinement)
        #expect(model.qualifiedDefinition == nil)
        #expect(appModel.activities.isEmpty)
        model.stop()
    }

    @Test("Sequence creator renders at the minimum Studio detail size")
    func rendering() async {
        let hold = source(
            name: "Hold",
            primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03)
        )
        let move = source(
            name: "Move Right",
            primitive: .translation(
                direction: .right,
                activationDistance: 0.06,
                minimumDirectionalAlignment: 0.86
            )
        )
        let (model, _, _) = await makeModel(sources: [hold, move])
        let view = CompoundGestureBuilderView(builder: model, onCreatePrimitive: {})
            .frame(width: 640, height: 560)

        #expect(ImageRenderer(content: view).cgImage != nil)
    }

    private func makeModel(
        sources: [CustomGestureDefinition]
    ) async -> (CompoundGestureBuilderModel, AppModel, MockRuntimeController) {
        var settings = GestureSettings.default
        settings.customGestures = sources
        let store = CompoundGestureConfigurationStore(
            configuration: KeyFlowConfiguration(revision: 3, gestureSettings: settings)
        )
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        await appModel.startIfNeeded()
        runtime.onMultitouchStatus?(.running)
        return (CompoundGestureBuilderModel(appModel: appModel), appModel, runtime)
    }

    private func performSequence(
        runtime: MockRuntimeController,
        projector: inout GestureLiveTouchProjector,
        start: TimeInterval,
        translationX: Double
    ) {
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: start, x: 0.4)))
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: start + 0.25, x: 0.4)))
        runtime.onLiveTouchSnapshot?(
            projector.project(frame(timestamp: start + 0.35, x: 0.4 + translationX))
        )
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: start + 0.45, x: nil)))
    }

    private func frame(timestamp: TimeInterval, x: Double?) -> RawTouchFrame {
        RawTouchFrame(
            points: x.map { coordinate in
                (1...4).map { index in
                    RawTouchPoint(
                        identifier: Int32(index),
                        state: 4,
                        x: coordinate + Double(index) * 0.01,
                        y: 0.48 + Double(index % 2) * 0.04,
                        size: 0.5
                    )
                }
            } ?? [],
            timestamp: timestamp
        )
    }

    private func source(
        name: String,
        primitive: CustomGesturePrimitive
    ) -> CustomGestureDefinition {
        CustomGestureDefinition(
            displayName: name,
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: primitive)],
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }

}

private actor CompoundGestureConfigurationStore: ConfigurationStoring {
    private var configuration: KeyFlowConfiguration

    init(configuration: KeyFlowConfiguration) {
        self.configuration = configuration
    }

    func load() async throws -> KeyFlowConfiguration { configuration }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
    }
}

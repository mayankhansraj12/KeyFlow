import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@Suite("Saved gesture Test Lab", .serialized)
@MainActor
struct SavedGestureTestModelTests {
    @Test("Intended and near-miss attempts are classified without action execution")
    func nonExecutingAttempts() async throws {
        let definition = qualifiedDefinition()
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        let store = SavedGestureConfigurationStore(
            configuration: KeyFlowConfiguration(revision: 2, gestureSettings: settings)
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
        let model = SavedGestureTestModel(appModel: appModel, definitionID: definition.id)
        model.start(maximumFramesPerSecond: 60)
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)

        model.arm(.shouldMatch)
        perform(
            runtime: runtime,
            projector: &projector,
            start: 1,
            translationX: 0.1
        )
        model.arm(.shouldNotMatch)
        perform(
            runtime: runtime,
            projector: &projector,
            start: 2,
            translationX: -0.1
        )

        #expect(model.attempts.count == 2)
        #expect(model.attempts.filter { $0.passed }.count == 2)
        #expect(appModel.activities.isEmpty)
        model.stop()
        #expect(runtime.inspectionFinishCount == 1)
    }

    @Test("Saved Test Lab renders at the minimum Studio detail size")
    func rendering() async {
        let definition = qualifiedDefinition()
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        let store = SavedGestureConfigurationStore(
            configuration: KeyFlowConfiguration(gestureSettings: settings)
        )
        let appModel = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        await appModel.startIfNeeded()
        let view = SavedGestureTestView(appModel: appModel, definitionID: definition.id)
            .frame(width: 640, height: 560)

        #expect(ImageRenderer(content: view).cgImage != nil)
    }

    @Test("Shape Test Lab waits for lift and reports continuous release-time similarity")
    func shapeSimilarity() async throws {
        let points = lShape()
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [
                points,
                points.map { NormalizedPoint(x: $0.x, y: $0.y + 0.002) },
                points.map { NormalizedPoint(x: $0.x, y: $0.y - 0.002) },
            ],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        let definition = qualifiedShapeDefinition(template: template)
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        let store = SavedGestureConfigurationStore(
            configuration: KeyFlowConfiguration(gestureSettings: settings)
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
        let model = SavedGestureTestModel(appModel: appModel, definitionID: definition.id)
        model.start(maximumFramesPerSecond: 60)
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)

        model.arm(.shouldMatch)
        for (index, point) in points.enumerated() {
            runtime.onLiveTouchSnapshot?(
                projector.project(shapeFrame(timestamp: 1 + Double(index) * 0.04, point: point))
            )
            #expect(model.liveShapeAssessment == nil)
        }
        runtime.onLiveTouchSnapshot?(
            projector.project(shapeFrame(timestamp: 2, point: nil))
        )

        let assessment = try #require(model.attempts.last?.shapeAssessment)
        #expect(assessment.didMatch)
        #expect(assessment.similarity >= assessment.requiredSimilarity)
        #expect(model.usesReleaseTimeShapeEvaluation)
        model.stop()
    }

    private func perform(
        runtime: MockRuntimeController,
        projector: inout GestureLiveTouchProjector,
        start: TimeInterval,
        translationX: Double
    ) {
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: start, x: 0.4)))
        runtime.onLiveTouchSnapshot?(
            projector.project(frame(timestamp: start + 0.1, x: 0.4 + translationX))
        )
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: start + 0.2, x: nil)))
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

    private func qualifiedDefinition() -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: false,
            displayName: "Move Right",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.06,
                        minimumDirectionalAlignment: 0.86
                    )
                )
            ],
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }

    private func qualifiedShapeDefinition(
        template: GestureShapeTemplate
    ) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: false,
            displayName: "Four-Finger L",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: .shape(template))],
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }

    private func lShape() -> [NormalizedPoint] {
        [
            NormalizedPoint(x: 0.2, y: 0.2),
            NormalizedPoint(x: 0.32, y: 0.2),
            NormalizedPoint(x: 0.44, y: 0.2),
            NormalizedPoint(x: 0.56, y: 0.2),
            NormalizedPoint(x: 0.68, y: 0.2),
            NormalizedPoint(x: 0.8, y: 0.2),
            NormalizedPoint(x: 0.8, y: 0.32),
            NormalizedPoint(x: 0.8, y: 0.44),
            NormalizedPoint(x: 0.8, y: 0.56),
            NormalizedPoint(x: 0.8, y: 0.68),
            NormalizedPoint(x: 0.8, y: 0.78),
        ]
    }

    private func shapeFrame(timestamp: TimeInterval, point: NormalizedPoint?) -> RawTouchFrame {
        let points: [RawTouchPoint]
        if let point {
            points = (1...4).map { index in
                let xOffset = Double(index - 2) * 0.006
                let yOffset = Double(index % 2) * 0.006
                return RawTouchPoint(
                    identifier: Int32(index),
                    state: 4,
                    x: point.x + xOffset,
                    y: point.y + yOffset,
                    size: 0.5
                )
            }
        } else {
            points = []
        }
        return RawTouchFrame(points: points, timestamp: timestamp)
    }
}

private actor SavedGestureConfigurationStore: ConfigurationStoring {
    private var configuration: KeyFlowConfiguration

    init(configuration: KeyFlowConfiguration) {
        self.configuration = configuration
    }

    func load() async throws -> KeyFlowConfiguration { configuration }
    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
    }
}

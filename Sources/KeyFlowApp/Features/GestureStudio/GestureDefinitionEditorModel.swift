import Foundation
import KeyFlowCore

enum GestureDefinitionEditorError: LocalizedError {
    case shapeRequiresReteaching
    case invalidDefinition

    var errorDescription: String? {
        switch self {
        case .shapeRequiresReteaching:
            "That setting would restore size or orientation information that was intentionally discarded. Use Re-teach from Examples to make this change safely."
        case .invalidDefinition:
            "These settings do not form a valid gesture definition. Review the highlighted controls."
        }
    }
}

/// Edits a saved gesture in place. Name changes keep its qualification;
/// any change to how it recognizes contacts marks it Needs Retest, so it
/// stays saved but does not run until Test Lab qualifies it again.
@MainActor
final class GestureDefinitionEditorModel: ObservableObject {
    let original: CustomGestureDefinition
    private let originalShapeMatchThresholdPercentage: Double

    @Published var displayName: String
    @Published var fingerCount: Int
    @Published var coexistence: CustomGestureCoexistence
    @Published var initialZone: GestureSurfaceZone
    @Published var shapeFlexibility: GestureShapeFlexibility
    @Published var shapeMatchThresholdPercentage: Double
    @Published var errorMessage: String?

    init(definition: CustomGestureDefinition) {
        original = definition
        displayName = definition.displayName
        fingerCount = definition.fingerRange.minimum
        coexistence = definition.coexistence
        initialZone = definition.stages.first?.initialZone ?? .center
        let percentage: Double
        if let template = definition.stages.compactMap(\.primitive.shapeTemplate).first {
            shapeFlexibility = GestureShapeFlexibility(
                isScaleInvariant: template.isScaleInvariant,
                isRotationInvariant: template.isRotationInvariant
            )
            percentage = template.requiredSimilarity * 100
        } else {
            shapeFlexibility = .taught
            percentage = 85
        }
        shapeMatchThresholdPercentage = percentage
        originalShapeMatchThresholdPercentage = percentage
    }

    var availableFingerCounts: [Int] {
        if original.stages.contains(where: { stage in
            if case .contactSequence = stage.primitive { return true }
            return false
        }) {
            return [original.fingerRange.minimum]
        }
        let minimum =
            original.activation == .continuousOneAxis || original.activation == .continuousTwoAxis
            ? 4 : GestureFrame.minimumContactCount
        return Array(minimum...GestureFrame.maximumContactCount)
    }

    var hasShape: Bool {
        original.stages.contains { $0.primitive.shapeTemplate != nil }
    }

    var trimmedDisplayName: String {
        displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isDisplayNameValid: Bool {
        !trimmedDisplayName.isEmpty
            && trimmedDisplayName.count <= CustomGestureValidator.maximumNameLength
    }

    /// Re-teaching records one single-stage gesture; a sequence keeps its
    /// stages and is changed through its building blocks instead.
    var canReteach: Bool { original.stages.count == 1 }

    /// Whether saving the current settings requires a new Test Lab pass.
    var requiresRetest: Bool {
        guard let candidate = try? preparedDefinition() else { return false }
        return candidate.qualification.state == .needsRetest
            && original.qualification.state != .needsRetest
    }

    var canChangeCoexistence: Bool {
        guard original.stages.count == 1, let primitive = original.stages.first?.primitive else { return false }
        if case .zone = primitive { return false }
        return true
    }

    var unavailableShapeFlexibilities: Set<GestureShapeFlexibility> {
        guard let template = original.stages.compactMap(\.primitive.shapeTemplate).first else { return [] }
        return Set(
            GestureShapeFlexibility.allCases.filter { option in
                (template.isScaleInvariant && !option.isScaleInvariant)
                    || (template.isRotationInvariant && !option.isRotationInvariant)
            })
    }

    func chooseShapeFlexibility(_ option: GestureShapeFlexibility) {
        guard !unavailableShapeFlexibilities.contains(option) else {
            errorMessage = GestureDefinitionEditorError.shapeRequiresReteaching.localizedDescription
            return
        }
        shapeFlexibility = option
        if option == .freeTransform { coexistence = .lateSuppression }
        errorMessage = nil
    }

    func updateFingerCount(_ count: Int) {
        guard availableFingerCounts.contains(count) else { return }
        fingerCount = count
        if count < 3 { coexistence = .lateSuppression }
        errorMessage = nil
    }

    func preparedDefinition() throws -> CustomGestureDefinition {
        var definition = original
        definition.displayName = trimmedDisplayName
        definition.fingerRange = CustomGestureFingerRange(minimum: fingerCount, maximum: fingerCount)
        if canChangeCoexistence {
            definition.coexistence = coexistence
        }
        for index in definition.stages.indices {
            definition.stages[index].primitive = try editedPrimitive(
                original.stages[index].primitive
            )
        }
        if canChangeCoexistence {
            definition.stages[0].initialZone = coexistence == .earlyReservation ? initialZone : nil
        }
        if !definition.hasSameRecognition(as: original) {
            definition.qualification = .needsRetest
        }
        guard CustomGestureValidator.validate(definition).isEmpty else {
            throw GestureDefinitionEditorError.invalidDefinition
        }
        return definition
    }

    private func editedPrimitive(
        _ primitive: CustomGesturePrimitive
    ) throws -> CustomGesturePrimitive {
        switch primitive {
        case let .shape(template):
            let broadened: GestureShapeTemplate
            do {
                broadened = try template.broadened(
                    isScaleInvariant: shapeFlexibility.isScaleInvariant,
                    isRotationInvariant: shapeFlexibility.isRotationInvariant
                )
            } catch {
                throw GestureDefinitionEditorError.shapeRequiresReteaching
            }
            // An untouched score keeps the stored tolerance exactly, so a
            // name-only edit never changes recognition through rounding.
            guard shapeMatchThresholdPercentage != originalShapeMatchThresholdPercentage else {
                return .shape(broadened)
            }
            let percentage = min(
                max(shapeMatchThresholdPercentage, GestureMatchThresholdControl.range.lowerBound),
                GestureMatchThresholdControl.range.upperBound
            )
            return .shape(try broadened.replacingRequiredSimilarity(percentage / 100))
        case .tap, .physicalClick, .hold, .translation, .scale, .rotation, .zone,
            .contactSequence, .unsupported:
            return primitive
        }
    }
}

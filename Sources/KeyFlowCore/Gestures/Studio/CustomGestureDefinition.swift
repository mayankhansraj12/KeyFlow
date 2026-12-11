import Foundation

public struct CustomGestureFingerRange: Codable, Equatable, Sendable {
    public var minimum: Int
    public var maximum: Int

    public init(minimum: Int, maximum: Int) {
        self.minimum = minimum
        self.maximum = maximum
    }

    public var closedRange: ClosedRange<Int>? {
        guard minimum >= GestureFrame.minimumContactCount,
            maximum <= GestureFrame.maximumContactCount,
            minimum <= maximum
        else { return nil }
        return minimum...maximum
    }
}

public enum CustomGestureActivation: String, Codable, CaseIterable, Hashable, Sendable {
    case discrete
    case continuousOneAxis
    case continuousTwoAxis
    case staged
}

public enum CustomGestureCoexistence: String, Codable, CaseIterable, Sendable {
    case lateSuppression
    case earlyReservation
}

public enum CustomGestureQualificationState: String, Codable, Sendable {
    case draft
    case qualified
    case needsRetest
    case unsupported
}

public enum CustomGestureVerificationLevel: String, Codable, Sendable {
    case positiveExamplesOnly
    case safetyTested
}

public struct CustomGestureQualification: Codable, Equatable, Sendable {
    /// Version 2 (KeyFlow 0.2.0): staggered-lift feature continuity, size-relative
    /// shape scoring, separated sequential lifts, compound turn-point rebasing,
    /// aspect-aware geometry, and full-contact intent inference. Older
    /// qualifications compile to nothing and show Needs Retest until Test Lab
    /// requalifies them.
    public static let currentAlgorithmVersion = 2

    public var state: CustomGestureQualificationState
    public var algorithmVersion: Int
    public var testedSampleCount: Int
    public var verificationLevel: CustomGestureVerificationLevel
    public var qualifiedAt: Date?

    public init(
        state: CustomGestureQualificationState = .draft,
        algorithmVersion: Int = currentAlgorithmVersion,
        testedSampleCount: Int = 0,
        verificationLevel: CustomGestureVerificationLevel? = nil,
        qualifiedAt: Date? = nil
    ) {
        self.state = state
        self.algorithmVersion = algorithmVersion
        self.testedSampleCount = max(0, testedSampleCount)
        self.verificationLevel =
            verificationLevel
            ?? (state == .qualified && testedSampleCount >= 6 ? .safetyTested : .positiveExamplesOnly)
        self.qualifiedAt = qualifiedAt
    }

    public static let draft = CustomGestureQualification()

    private enum CodingKeys: String, CodingKey {
        case state
        case algorithmVersion
        case testedSampleCount
        case verificationLevel
        case qualifiedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawState = try container.decodeIfPresent(String.self, forKey: .state) ?? "draft"
        state = CustomGestureQualificationState(rawValue: rawState) ?? .unsupported
        algorithmVersion = try container.decodeIfPresent(Int.self, forKey: .algorithmVersion) ?? 0
        testedSampleCount = max(
            0,
            try container.decodeIfPresent(Int.self, forKey: .testedSampleCount) ?? 0
        )
        verificationLevel =
            try container.decodeIfPresent(CustomGestureVerificationLevel.self, forKey: .verificationLevel)
            ?? (state == .qualified ? .safetyTested : .positiveExamplesOnly)
        qualifiedAt = try container.decodeIfPresent(Date.self, forKey: .qualifiedAt)
    }
}

public enum CustomGestureAction: Equatable, Sendable {
    case supported(ActionDefinition)
    case unsupported(kind: String)
}

extension CustomGestureAction: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind
        case value
        case keyStroke
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawKind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
        let value = try container.decodeIfPresent(String.self, forKey: .value) ?? ""
        let keyStroke = try? container.decodeIfPresent(KeyStroke.self, forKey: .keyStroke)
        if let kind = ActionKind(rawValue: rawKind) {
            self = .supported(ActionDefinition(kind: kind, value: value, keyStroke: keyStroke))
        } else {
            self = .unsupported(kind: rawKind)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .supported(action):
            try container.encode(action.kind.rawValue, forKey: .kind)
            try container.encode(action.value, forKey: .value)
            try container.encodeIfPresent(action.keyStroke, forKey: .keyStroke)
        case let .unsupported(kind):
            try container.encode(kind, forKey: .kind)
            try container.encode("", forKey: .value)
        }
    }
}

public enum CustomGesturePrimitive: Equatable, Sendable {
    case tap(maximumMovement: Double)
    case physicalClick(maximumMovement: Double)
    case hold(minimumDuration: TimeInterval, maximumMovement: Double)
    case translation(
        direction: GestureTranslationDirection,
        activationDistance: Double,
        minimumDirectionalAlignment: Double
    )
    case scale(direction: GestureScaleDirection, activationDelta: Double)
    case rotation(direction: GestureRotationDirection, activationRadians: Double)
    case zone(end: GestureSurfaceZone?)
    case contactSequence(releaseOrder: [Int])
    case shape(GestureShapeTemplate)
    case unsupported(kind: String)
}

extension CustomGesturePrimitive: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind
        case maximumMovement
        case minimumDuration
        case direction
        case activationDistance
        case minimumDirectionalAlignment
        case activationDelta
        case activationRadians
        case end
        case releaseOrder
        case template
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
        switch kind {
        case "tap":
            self = .tap(
                maximumMovement: try container.decodeIfPresent(Double.self, forKey: .maximumMovement) ?? 0.025
            )
        case "physicalClick":
            self = .physicalClick(
                maximumMovement: try container.decodeIfPresent(
                    Double.self,
                    forKey: .maximumMovement
                ) ?? 0.05
            )
        case "hold":
            self = .hold(
                minimumDuration: try container.decodeIfPresent(Double.self, forKey: .minimumDuration) ?? 0.45,
                maximumMovement: try container.decodeIfPresent(Double.self, forKey: .maximumMovement) ?? 0.025
            )
        case "translation":
            let rawDirection = try container.decodeIfPresent(String.self, forKey: .direction) ?? ""
            guard let direction = GestureTranslationDirection(rawValue: rawDirection) else {
                self = .unsupported(kind: "translation:\(rawDirection)")
                return
            }
            self = .translation(
                direction: direction,
                activationDistance: try container.decodeIfPresent(Double.self, forKey: .activationDistance) ?? 0.03,
                minimumDirectionalAlignment: try container.decodeIfPresent(
                    Double.self,
                    forKey: .minimumDirectionalAlignment
                ) ?? 0.82
            )
        case "scale":
            let rawDirection = try container.decodeIfPresent(String.self, forKey: .direction) ?? ""
            guard let direction = GestureScaleDirection(rawValue: rawDirection) else {
                self = .unsupported(kind: "scale:\(rawDirection)")
                return
            }
            self = .scale(
                direction: direction,
                activationDelta: try container.decodeIfPresent(Double.self, forKey: .activationDelta) ?? 0.15
            )
        case "rotation":
            let rawDirection = try container.decodeIfPresent(String.self, forKey: .direction) ?? ""
            guard let direction = GestureRotationDirection(rawValue: rawDirection) else {
                self = .unsupported(kind: "rotation:\(rawDirection)")
                return
            }
            self = .rotation(
                direction: direction,
                activationRadians: try container.decodeIfPresent(Double.self, forKey: .activationRadians) ?? 0.22
            )
        case "zone":
            self = .zone(end: try container.decodeIfPresent(GestureSurfaceZone.self, forKey: .end))
        case "contactSequence":
            self = .contactSequence(
                releaseOrder: try container.decodeIfPresent([Int].self, forKey: .releaseOrder) ?? []
            )
        case "shape":
            if let template = try? container.decode(GestureShapeTemplate.self, forKey: .template) {
                self = .shape(template)
            } else {
                self = .unsupported(kind: "shape:invalid")
            }
        default:
            self = .unsupported(kind: kind)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .tap(maximumMovement):
            try container.encode("tap", forKey: .kind)
            try container.encode(maximumMovement, forKey: .maximumMovement)
        case let .physicalClick(maximumMovement):
            try container.encode("physicalClick", forKey: .kind)
            try container.encode(maximumMovement, forKey: .maximumMovement)
        case let .hold(minimumDuration, maximumMovement):
            try container.encode("hold", forKey: .kind)
            try container.encode(minimumDuration, forKey: .minimumDuration)
            try container.encode(maximumMovement, forKey: .maximumMovement)
        case let .translation(direction, activationDistance, alignment):
            try container.encode("translation", forKey: .kind)
            try container.encode(direction, forKey: .direction)
            try container.encode(activationDistance, forKey: .activationDistance)
            try container.encode(alignment, forKey: .minimumDirectionalAlignment)
        case let .scale(direction, activationDelta):
            try container.encode("scale", forKey: .kind)
            try container.encode(direction, forKey: .direction)
            try container.encode(activationDelta, forKey: .activationDelta)
        case let .rotation(direction, activationRadians):
            try container.encode("rotation", forKey: .kind)
            try container.encode(direction, forKey: .direction)
            try container.encode(activationRadians, forKey: .activationRadians)
        case let .zone(end):
            try container.encode("zone", forKey: .kind)
            try container.encodeIfPresent(end, forKey: .end)
        case let .contactSequence(releaseOrder):
            try container.encode("contactSequence", forKey: .kind)
            try container.encode(releaseOrder, forKey: .releaseOrder)
        case let .shape(template):
            try container.encode("shape", forKey: .kind)
            try container.encode(template, forKey: .template)
        case let .unsupported(kind):
            try container.encode(kind, forKey: .kind)
        }
    }
}

public struct CustomGestureStage: Codable, Equatable, Sendable {
    public var primitive: CustomGesturePrimitive
    public var initialZone: GestureSurfaceZone?
    public var maximumDuration: TimeInterval

    public init(
        primitive: CustomGesturePrimitive,
        initialZone: GestureSurfaceZone? = nil,
        maximumDuration: TimeInterval = 2
    ) {
        self.primitive = primitive
        self.initialZone = initialZone
        self.maximumDuration = maximumDuration
    }
}

public struct CustomGestureDefinition: Identifiable, Codable, Equatable, Sendable {
    public static let currentDefinitionVersion = 1
    public static let maximumStageCount = 3

    public var definitionVersion: Int
    public var id: UUID
    public var isEnabled: Bool
    public var displayName: String
    public var fingerRange: CustomGestureFingerRange
    public var stages: [CustomGestureStage]
    public var activation: CustomGestureActivation
    public var coexistence: CustomGestureCoexistence
    public var action: CustomGestureAction?
    public var qualification: CustomGestureQualification
    public var revision: Int
    public var userOrder: Int

    public init(
        definitionVersion: Int = currentDefinitionVersion,
        id: UUID = UUID(),
        isEnabled: Bool = false,
        displayName: String,
        fingerRange: CustomGestureFingerRange,
        stages: [CustomGestureStage],
        activation: CustomGestureActivation = .discrete,
        coexistence: CustomGestureCoexistence = .lateSuppression,
        action: CustomGestureAction? = nil,
        qualification: CustomGestureQualification = .draft,
        revision: Int = 0,
        userOrder: Int = 0
    ) {
        self.definitionVersion = definitionVersion
        self.id = id
        self.isEnabled = isEnabled
        self.displayName = displayName
        self.fingerRange = fingerRange
        self.stages = stages
        self.activation = activation
        self.coexistence = coexistence
        self.action = action
        self.qualification = qualification
        self.revision = revision
        self.userOrder = userOrder
        disableUnsupportedContent()
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var containsUnsupportedContent = false
        definitionVersion = try container.decodeIfPresent(Int.self, forKey: .definitionVersion) ?? 0
        id = try container.decode(UUID.self, forKey: .id)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        fingerRange =
            try container.decodeIfPresent(CustomGestureFingerRange.self, forKey: .fingerRange)
            ?? CustomGestureFingerRange(minimum: 0, maximum: 0)
        stages = try container.decodeIfPresent([CustomGestureStage].self, forKey: .stages) ?? []
        let rawActivation = try container.decodeIfPresent(String.self, forKey: .activation) ?? "discrete"
        if let decodedActivation = CustomGestureActivation(rawValue: rawActivation) {
            activation = decodedActivation
        } else {
            activation = .discrete
            containsUnsupportedContent = true
        }
        let rawCoexistence =
            try container.decodeIfPresent(String.self, forKey: .coexistence) ?? "lateSuppression"
        if let decodedCoexistence = CustomGestureCoexistence(rawValue: rawCoexistence) {
            coexistence = decodedCoexistence
        } else {
            coexistence = .lateSuppression
            containsUnsupportedContent = true
        }
        action = try container.decodeIfPresent(CustomGestureAction.self, forKey: .action)
        qualification =
            try container.decodeIfPresent(CustomGestureQualification.self, forKey: .qualification)
            ?? .draft
        revision = try container.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        userOrder = try container.decodeIfPresent(Int.self, forKey: .userOrder) ?? 0
        disableUnsupportedContent()
        if containsUnsupportedContent {
            isEnabled = false
            qualification.state = .unsupported
        }
    }

    private mutating func disableUnsupportedContent() {
        let hasUnsupportedPrimitive = stages.contains {
            if case .unsupported = $0.primitive { return true }
            return false
        }
        let hasUnsupportedAction: Bool
        if case .unsupported = action { hasUnsupportedAction = true } else { hasUnsupportedAction = false }
        if definitionVersion != Self.currentDefinitionVersion || hasUnsupportedPrimitive || hasUnsupportedAction {
            isEnabled = false
            qualification.state = .unsupported
        }
    }
}

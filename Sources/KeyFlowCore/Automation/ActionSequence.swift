import Foundation

/// A named list of actions run in order, with optional waits between them.
/// Any trigger runs one through a Run Sequence action.
public struct ActionSequence: Codable, Hashable, Identifiable, Sendable {
    public static let maximumSteps = 16
    public static let maximumNameLength = 64
    public static let maximumStepDelayMilliseconds = 10_000
    public static let maximumTotalDelayMilliseconds = 30_000

    public var id: UUID
    public var name: String
    public var steps: [ActionStep]
    /// What a trigger does while the sequence is already running.
    public var concurrency: SequenceConcurrency
    /// Whether a `keyflow://run/<id>` link may run it.
    public var allowsExternalTrigger: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        steps: [ActionStep] = [],
        concurrency: SequenceConcurrency = .ignoreWhileRunning,
        allowsExternalTrigger: Bool = false
    ) {
        self.id = id
        self.name = name
        self.steps = steps
        self.concurrency = concurrency
        self.allowsExternalTrigger = allowsExternalTrigger
    }

    public var totalDelayMilliseconds: Int { steps.map(\.delayBeforeMilliseconds).reduce(0, +) }
}

public struct ActionStep: Codable, Hashable, Sendable {
    public var action: ActionDefinition
    public var delayBeforeMilliseconds: Int

    public init(action: ActionDefinition, delayBeforeMilliseconds: Int = 0) {
        self.action = action
        self.delayBeforeMilliseconds = delayBeforeMilliseconds
    }
}

public enum SequenceConcurrency: String, Codable, CaseIterable, Identifiable, Sendable {
    case ignoreWhileRunning
    case restart

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ignoreWhileRunning: "Ignore While Running"
        case .restart: "Start Over"
        }
    }
}

/// Sequences and the external trigger switch, stored with the application
/// preferences (schema 27).
public struct AutomationSettings: Codable, Equatable, Sendable {
    public static let maximumSequences = 64

    public var sequences: [ActionSequence]
    /// Off by default: `keyflow://` links do nothing until turned on.
    public var externalTriggersEnabled: Bool

    public init(sequences: [ActionSequence] = [], externalTriggersEnabled: Bool = false) {
        self.sequences = sequences
        self.externalTriggersEnabled = externalTriggersEnabled
    }

    public static let `default` = AutomationSettings()

    public func sequence(id: UUID) -> ActionSequence? {
        sequences.first { $0.id == id }
    }

    private enum CodingKeys: String, CodingKey {
        case sequences
        case externalTriggersEnabled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sequences = Array(
            ((try? container.decodeIfPresent([ActionSequence].self, forKey: .sequences)) ?? nil ?? [])
                .prefix(Self.maximumSequences))
        externalTriggersEnabled = try container.decodeIfPresent(Bool.self, forKey: .externalTriggersEnabled) ?? false
    }
}

public enum ActionSequenceIssue: Equatable, Sendable {
    case missingName
    case nameTooLong
    case noSteps
    case tooManySteps
    case delayOutOfRange(step: Int)
    case totalDelayTooLong
    case unsupportedStep(step: Int)
    case invalidStep(step: Int, MappingValidationError)

    public var message: String {
        switch self {
        case .missingName: "Give the sequence a name."
        case .nameTooLong: "Use a name of at most 64 characters."
        case .noSteps: "Add at least one step."
        case .tooManySteps: "A sequence holds at most 16 steps."
        case let .delayOutOfRange(step): "Step \(step + 1) waits longer than 10 seconds."
        case .totalDelayTooLong: "The waits add up to more than 30 seconds."
        case let .unsupportedStep(step): "Step \(step + 1) can't be part of a sequence."
        case let .invalidStep(step, error): "Step \(step + 1): \(error.localizedDescription)"
        }
    }
}

public enum ActionSequenceValidator {
    public static func validate(_ sequence: ActionSequence) -> [ActionSequenceIssue] {
        var issues: [ActionSequenceIssue] = []
        let name = sequence.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { issues.append(.missingName) }
        if name.count > ActionSequence.maximumNameLength { issues.append(.nameTooLong) }
        if sequence.steps.isEmpty { issues.append(.noSteps) }
        if sequence.steps.count > ActionSequence.maximumSteps { issues.append(.tooManySteps) }
        for (index, step) in sequence.steps.enumerated() {
            if !(0...ActionSequence.maximumStepDelayMilliseconds).contains(step.delayBeforeMilliseconds) {
                issues.append(.delayOutOfRange(step: index))
            }
            if !ActionCatalog.allows(step.action.kind, in: .sequenceStep) {
                issues.append(.unsupportedStep(step: index))
            } else if let error = ActionArgumentValidator.issue(for: step.action) {
                issues.append(.invalidStep(step: index, error))
            }
        }
        if sequence.totalDelayMilliseconds > ActionSequence.maximumTotalDelayMilliseconds {
            issues.append(.totalDelayTooLong)
        }
        return issues
    }
}

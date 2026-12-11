/// Explains what a key chord would do right now, step by step, so a missed
/// shortcut can be diagnosed without guessing.
public enum TriggerExplainer {
    public struct State: Equatable, Sendable {
        public var accessibilityGranted: Bool
        public var secureInputOn: Bool
        public var isPaused: Bool
        public var frontmostBundleIdentifier: String?

        public init(
            accessibilityGranted: Bool = true,
            secureInputOn: Bool = false,
            isPaused: Bool = false,
            frontmostBundleIdentifier: String? = nil
        ) {
            self.accessibilityGranted = accessibilityGranted
            self.secureInputOn = secureInputOn
            self.isPaused = isPaused
            self.frontmostBundleIdentifier = frontmostBundleIdentifier
        }
    }

    public enum Step: Equatable, Sendable {
        case accessibilityMissing
        case secureInput
        case paused
        case suspendedInApp
        case noRule
        case disabled(String)
        case invalid(String, String)
        case conflicting(String)
        case wrongApp(String)
        case overridden(String, by: String)
        case wouldRun(String)

        /// Whether this step stops the shortcut from running.
        public var isBlocking: Bool {
            if case .wouldRun = self { return false }
            if case .overridden = self { return false }
            return true
        }
    }

    public static func explain(
        keyCode: UInt16,
        modifiers: ModifierKeys,
        configuration: KeyFlowConfiguration,
        state: State
    ) -> [Step] {
        var steps: [Step] = []
        if !state.accessibilityGranted { steps.append(.accessibilityMissing) }
        if state.secureInputOn { steps.append(.secureInput) }
        if state.isPaused { steps.append(.paused) }
        let suspended = configuration.applicationPreferences.suspendedApplications
        if let frontmost = state.frontmostBundleIdentifier,
            suspended.contains(where: { $0.caseInsensitiveCompare(frontmost) == .orderedSame })
        {
            steps.append(.suspendedInApp)
        }

        let chord = modifiers.intersection(.supportedMask)
        let sameKeys = configuration.mappings.filter {
            $0.trigger.kind == .keyboard && $0.trigger.keyCode == keyCode
                && $0.trigger.modifiers.intersection(.supportedMask) == chord
        }
        guard !sameKeys.isEmpty else { return steps + [.noRule] }
        let conflicts = MappingCollectionValidator.conflictingMappingIDs(in: configuration.mappings)
        let snapshot = RuntimeSnapshot(configuration: configuration)
        let application = snapshot.applications.index(of: state.frontmostBundleIdentifier)
        let firing = snapshot.keyboardIndex.ruleIndex(keyCode: keyCode, modifiers: chord, application: application)
            .map { snapshot.keyboardMappings[Int($0)] }

        for mapping in sameKeys {
            if mapping.id == firing?.id { continue }
            if !mapping.isEnabled {
                steps.append(.disabled(mapping.name))
            } else if let error = MappingValidator.validate(mapping).first {
                steps.append(.invalid(mapping.name, error.localizedDescription))
            } else if conflicts.contains(mapping.id) {
                steps.append(.conflicting(mapping.name))
            } else if let condition = mapping.applicationCondition,
                !condition.applies(to: state.frontmostBundleIdentifier)
            {
                steps.append(.wrongApp(mapping.name))
            } else if let firing {
                steps.append(.overridden(mapping.name, by: firing.name))
            }
        }
        if let firing { steps.append(.wouldRun(firing.name)) }
        return steps
    }
}

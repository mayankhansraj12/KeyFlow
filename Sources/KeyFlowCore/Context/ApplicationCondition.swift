/// Limits a shortcut to some apps, or to every app except some.
public struct ApplicationCondition: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Identifiable, Sendable {
        case onlyIn
        case exceptIn

        public var id: String { rawValue }
    }

    public static let maximumApplications = 32

    public var mode: Mode
    /// Bundle identifiers, compared without regard to case.
    public var bundleIdentifiers: [String]

    public init(mode: Mode, bundleIdentifiers: [String]) {
        self.mode = mode
        self.bundleIdentifiers = bundleIdentifiers
    }

    var normalizedIdentifiers: Set<String> {
        Set(bundleIdentifiers.map { $0.lowercased() })
    }

    /// Whether a rule with this condition applies in the app `bundleIdentifier`
    /// (nil when the frontmost app is unknown).
    public func applies(to bundleIdentifier: String?) -> Bool {
        let contains = bundleIdentifier.map { normalizedIdentifiers.contains($0.lowercased()) } ?? false
        switch mode {
        case .onlyIn: return contains
        case .exceptIn: return !contains
        }
    }

    /// Whether two rules on the same keys could both apply in one app, which
    /// makes them a conflict. An only-in rule overrides an everywhere or
    /// everywhere-except rule instead of conflicting with it.
    public static func domainsOverlap(_ lhs: ApplicationCondition?, _ rhs: ApplicationCondition?) -> Bool {
        switch (lhs?.mode, rhs?.mode) {
        case (nil, nil), (nil, .exceptIn), (.exceptIn, nil), (.exceptIn, .exceptIn):
            return true
        case (.onlyIn, .onlyIn):
            guard let lhs, let rhs else { return false }
            return !lhs.normalizedIdentifiers.isDisjoint(with: rhs.normalizedIdentifiers)
        case (.onlyIn, _), (_, .onlyIn):
            return false
        }
    }
}

/// Bundle identifiers compiled to small integers once per runtime snapshot,
/// so the event tap compares integers instead of strings.
public struct ApplicationContextTable: Equatable, Sendable {
    public static let unknown: Int32 = -1
    public static let maximumSuspendedApplications = 64

    private let indices: [String: Int32]
    private let suspended: Set<Int32>

    public init(conditions: [ApplicationCondition?], suspendedApplications: [String]) {
        var indices: [String: Int32] = [:]
        func register(_ identifier: String) -> Int32 {
            let key = identifier.lowercased()
            if let existing = indices[key] { return existing }
            let next = Int32(indices.count)
            indices[key] = next
            return next
        }
        for condition in conditions.compactMap(\.self) {
            for identifier in condition.bundleIdentifiers { _ = register(identifier) }
        }
        suspended = Set(suspendedApplications.prefix(Self.maximumSuspendedApplications).map(register))
        self.indices = indices
    }

    /// The index of `bundleIdentifier`, or `unknown` when no rule names it.
    public func index(of bundleIdentifier: String?) -> Int32 {
        guard let bundleIdentifier else { return Self.unknown }
        return indices[bundleIdentifier.lowercased()] ?? Self.unknown
    }

    public func isSuspended(_ index: Int32) -> Bool {
        index != Self.unknown && suspended.contains(index)
    }

    /// The condition with identifiers replaced by indices.
    func compile(_ condition: ApplicationCondition?) -> CompiledApplicationCondition? {
        guard let condition else { return nil }
        return CompiledApplicationCondition(
            isOnlyIn: condition.mode == .onlyIn,
            applications: Set(condition.bundleIdentifiers.map { index(of: $0) })
        )
    }
}

struct CompiledApplicationCondition: Equatable, Sendable {
    let isOnlyIn: Bool
    let applications: Set<Int32>

    func contains(_ index: Int32) -> Bool {
        index != ApplicationContextTable.unknown && applications.contains(index)
    }
}

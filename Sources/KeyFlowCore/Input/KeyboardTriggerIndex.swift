/// Keyboard rules keyed by key code and supported modifier bits, built once per
/// runtime snapshot so a key press costs one dictionary lookup instead of a scan.
/// Modifier-tap rules share the table under keys no chord can have.
public struct KeyboardTriggerIndex: Sendable, Equatable {
    /// At most this many rules share one trigger (different apps).
    public static let maximumCandidates = 8

    private let rulesByTrigger: [UInt32: [Int32]]
    private let conditions: [CompiledApplicationCondition?]

    /// Indexes `mappings` in order. Rules on the same chord are kept in order
    /// for app precedence; without app conditions the earlier one wins.
    public init(mappings: [Mapping], applications: ApplicationContextTable? = nil) {
        let table =
            applications
            ?? ApplicationContextTable(conditions: mappings.map(\.applicationCondition), suspendedApplications: [])
        var index: [UInt32: [Int32]] = [:]
        index.reserveCapacity(mappings.count)
        for (position, mapping) in mappings.enumerated() {
            guard let keyCode = mapping.trigger.keyCode else { continue }
            let key =
                mapping.trigger.kind == .modifierTap
                ? Self.tapKey(keyCode: keyCode)
                : Self.key(keyCode: keyCode, modifiers: mapping.trigger.modifiers)
            if index[key, default: []].count < Self.maximumCandidates {
                index[key, default: []].append(Int32(position))
            }
        }
        rulesByTrigger = index
        conditions = mappings.map { table.compile($0.applicationCondition) }
    }

    /// The rule for this chord in the app at `application`: the first rule
    /// limited to that app, then the first rule that doesn't exclude it, then
    /// the first rule without a condition. An unknown app never matches an
    /// only-in rule.
    public func ruleIndex(
        keyCode: UInt16,
        modifiers: ModifierKeys,
        application: Int32 = ApplicationContextTable.unknown
    ) -> Int32? {
        rule(for: Self.key(keyCode: keyCode, modifiers: modifiers), application: application)
    }

    /// The modifier-tap rule for this key in the app at `application`, with
    /// the same precedence as chords.
    public func tapRuleIndex(keyCode: UInt16, application: Int32 = ApplicationContextTable.unknown) -> Int32? {
        rule(for: Self.tapKey(keyCode: keyCode), application: application)
    }

    private func rule(for key: UInt32, application: Int32) -> Int32? {
        guard let candidates = rulesByTrigger[key] else { return nil }
        var exceptMatch: Int32?
        var unconditional: Int32?
        for candidate in candidates {
            guard let condition = conditions[Int(candidate)] else {
                if unconditional == nil { unconditional = candidate }
                continue
            }
            if condition.isOnlyIn {
                if condition.contains(application) { return candidate }
            } else if exceptMatch == nil, !condition.contains(application) {
                exceptMatch = candidate
            }
        }
        return exceptMatch ?? unconditional
    }

    public var count: Int { rulesByTrigger.count }

    static func key(keyCode: UInt16, modifiers: ModifierKeys) -> UInt32 {
        UInt32(keyCode) << 8 | UInt32(truncatingIfNeeded: modifiers.intersection(.supportedMask).rawValue & 0xFF)
    }

    /// A chord's key fits in 24 bits, so bit 24 marks a modifier tap.
    static func tapKey(keyCode: UInt16) -> UInt32 {
        1 << 24 | UInt32(keyCode) << 8
    }
}

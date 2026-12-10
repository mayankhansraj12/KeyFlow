/// Keyboard rules keyed by key code and supported modifier bits, built once per
/// runtime snapshot so a key press costs one dictionary lookup instead of a scan.
public struct KeyboardTriggerIndex: Sendable, Equatable {
    private let firstRuleByChord: [UInt32: Int32]

    /// Indexes `mappings` in order; when two rules share a chord the earlier one
    /// wins, matching the order a linear scan would find.
    public init(mappings: [Mapping]) {
        var index: [UInt32: Int32] = [:]
        index.reserveCapacity(mappings.count)
        for (position, mapping) in mappings.enumerated() {
            guard let keyCode = mapping.trigger.keyCode else { continue }
            let key = Self.key(keyCode: keyCode, modifiers: mapping.trigger.modifiers)
            if index[key] == nil { index[key] = Int32(position) }
        }
        firstRuleByChord = index
    }

    /// The position of the first rule for this chord, if any.
    public func ruleIndex(keyCode: UInt16, modifiers: ModifierKeys) -> Int32? {
        firstRuleByChord[Self.key(keyCode: keyCode, modifiers: modifiers)]
    }

    public var count: Int { firstRuleByChord.count }

    static func key(keyCode: UInt16, modifiers: ModifierKeys) -> UInt32 {
        UInt32(keyCode) << 8 | UInt32(truncatingIfNeeded: modifiers.intersection(.supportedMask).rawValue & 0xFF)
    }
}

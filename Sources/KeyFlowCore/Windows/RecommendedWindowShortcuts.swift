/// The suggested Control-Option shortcuts for window layouts.
public enum RecommendedWindowShortcuts {
    public struct Entry: Equatable, Sendable {
        public let layout: WindowLayout
        public let keyCode: UInt16
        public let modifiers: ModifierKeys
    }

    /// What adding one recommended shortcut would do.
    public enum Outcome: Equatable, Sendable {
        case willAdd
        case alreadySet
        case conflict(String)
    }

    public static let entries: [Entry] = [
        Entry(layout: .leftHalf, keyCode: 123, modifiers: [.control, .option]),
        Entry(layout: .rightHalf, keyCode: 124, modifiers: [.control, .option]),
        Entry(layout: .topHalf, keyCode: 126, modifiers: [.control, .option]),
        Entry(layout: .bottomHalf, keyCode: 125, modifiers: [.control, .option]),
        Entry(layout: .maximize, keyCode: 36, modifiers: [.control, .option]),
        Entry(layout: .center, keyCode: 8, modifiers: [.control, .option]),
        Entry(layout: .restore, keyCode: 51, modifiers: [.control, .option]),
        Entry(layout: .topLeft, keyCode: 32, modifiers: [.control, .option]),
        Entry(layout: .topRight, keyCode: 34, modifiers: [.control, .option]),
        Entry(layout: .bottomLeft, keyCode: 38, modifiers: [.control, .option]),
        Entry(layout: .bottomRight, keyCode: 40, modifiers: [.control, .option]),
    ]

    /// Compares each entry with the existing rules.
    public static func outcomes(for mappings: [Mapping]) -> [(entry: Entry, outcome: Outcome)] {
        entries.map { entry in
            let sameKeys = mappings.first {
                $0.trigger.kind == .keyboard && $0.trigger.keyCode == entry.keyCode
                    && $0.trigger.modifiers.intersection(.supportedMask) == entry.modifiers
            }
            guard let sameKeys else { return (entry, .willAdd) }
            if sameKeys.action.kind == .windowLayout, sameKeys.action.value == entry.layout.rawValue {
                return (entry, .alreadySet)
            }
            return (entry, .conflict(sameKeys.name))
        }
    }

    /// The rule a recommended shortcut becomes.
    public static func mapping(for entry: Entry) -> Mapping {
        Mapping(
            name: "Move Window: \(entry.layout.displayName)",
            isEnabled: true,
            trigger: TriggerDefinition(kind: .keyboard, keyCode: entry.keyCode, modifiers: entry.modifiers),
            action: ActionDefinition(kind: .windowLayout, value: entry.layout.rawValue)
        )
    }
}

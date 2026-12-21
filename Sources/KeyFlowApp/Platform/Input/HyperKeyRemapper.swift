import Combine
import Foundation
import IOKit.hidsystem
import KeyFlowCore

/// Reads and writes the HID `UserKeyMapping` property, the mechanism behind
/// `hidutil property --set`. It needs no permission and lasts until logout.
protocol KeyRemapApplying: AnyObject {
    func currentMappings() -> [[String: Int]]
    func setMappings(_ mappings: [[String: Int]]) -> Bool
}

final class IOHIDKeyRemapApplier: KeyRemapApplying {
    private static let property = "UserKeyMapping"
    private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)

    func currentMappings() -> [[String: Int]] {
        guard let value = IOHIDEventSystemClientCopyProperty(client, Self.property as CFString) as? [[String: Any]]
        else {
            return []
        }
        return value.map { $0.compactMapValues { ($0 as? NSNumber)?.intValue } }
    }

    func setMappings(_ mappings: [[String: Int]]) -> Bool {
        IOHIDEventSystemClientSetProperty(client, Self.property as CFString, mappings as CFArray)
    }
}

/// Maps Caps Lock to F18 while Hyper Key is on and KeyFlow isn't paused, and
/// removes exactly that entry otherwise, leaving other mappings untouched.
@MainActor
final class HyperKeyRemapper: ObservableObject {
    enum Status: Equatable {
        case off
        case active
        /// Another app or System Settings already maps Caps Lock or F18.
        case conflict
        case failed
    }

    static let sourceKey = "HIDKeyboardModifierMappingSrc"
    static let destinationKey = "HIDKeyboardModifierMappingDst"
    static let capsLockUsage = 0x7_0000_0039
    static let f18Usage = 0x7_0000_006D
    static let appliedDefaultsKey = "hyperKey.mappingApplied"

    @Published private(set) var status: Status = .off
    private let applier: any KeyRemapApplying
    private let defaults: UserDefaults
    var observation: AnyCancellable?

    init(applier: any KeyRemapApplying = IOHIDKeyRemapApplier(), defaults: UserDefaults = .standard) {
        self.applier = applier
        self.defaults = defaults
    }

    private var ourEntry: [String: Int] {
        [Self.sourceKey: Self.capsLockUsage, Self.destinationKey: Self.f18Usage]
    }

    /// Applies or removes the mapping. Safe to call repeatedly.
    func setActive(_ active: Bool) {
        active ? apply() : remove()
    }

    /// At launch: if a previous run crashed with the mapping applied and Hyper
    /// is now off, take the mapping away so Caps Lock works again.
    func reconcile(enabled: Bool) {
        if !enabled, defaults.bool(forKey: Self.appliedDefaultsKey) { remove() }
    }

    private func apply() {
        var mappings = applier.currentMappings()
        if mappings.contains(ourEntry) {
            status = .active
            defaults.set(true, forKey: Self.appliedDefaultsKey)
            return
        }
        let involvesOurKeys = mappings.contains { entry in
            [Self.capsLockUsage, Self.f18Usage].contains(entry[Self.sourceKey] ?? -1)
                || [Self.capsLockUsage, Self.f18Usage].contains(entry[Self.destinationKey] ?? -1)
        }
        guard !involvesOurKeys else {
            status = .conflict
            return
        }
        mappings.append(ourEntry)
        guard applier.setMappings(mappings) else {
            status = .failed
            return
        }
        defaults.set(true, forKey: Self.appliedDefaultsKey)
        status = .active
    }

    private func remove() {
        let mappings = applier.currentMappings()
        if mappings.contains(ourEntry) {
            _ = applier.setMappings(mappings.filter { $0 != ourEntry })
        }
        defaults.set(false, forKey: Self.appliedDefaultsKey)
        status = .off
    }
}

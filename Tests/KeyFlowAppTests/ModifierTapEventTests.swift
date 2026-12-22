import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

/// What the scripted veto answers, and what it was asked.
private final class VetoScript: @unchecked Sendable {
    private let lock = NSLock()
    private var secureInput = false
    private var recent: [UInt32: TimeInterval] = [:]
    private var queries = 0

    var queryCount: Int { lock.withLock { queries } }
    func setSecureInput(_ isOn: Bool) { lock.withLock { secureInput = isOn } }
    func setSecondsSince(_ type: CGEventType, _ seconds: TimeInterval?) {
        lock.withLock { recent[type.rawValue] = seconds }
    }

    var veto: ModifierTapVeto {
        ModifierTapVeto(
            isSecureInputOn: { [self] in
                lock.withLock {
                    queries += 1
                    return secureInput
                }
            },
            secondsSinceLast: { [self] type in lock.withLock { recent[type.rawValue] ?? 3_600 } })
    }
}

private final class MatchLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []
    var names: [String] { lock.withLock { values } }
    func append(_ name: String) { lock.withLock { values.append(name) } }
}

/// An engine without an event tap, fed real `CGEvent` values that are never
/// posted. Times are relative to a moment two seconds ago.
private struct TapHarness {
    static let marker: Int64 = 9_910
    let engine: KeyboardEngine
    let matches = MatchLog()
    let script = VetoScript()
    let base = ProcessInfo.processInfo.systemUptime - 2

    init(_ mappings: [Mapping], preferences: ApplicationPreferences = .default) {
        engine = KeyboardEngine(
            syntheticMarker: Self.marker, onMatch: { [matches] in matches.append($0.name) }, onStatus: { _ in },
            onGestureClick: { _, _ in false }, modifierTapVeto: script.veto,
            installTap: { _, _ in nil })
        engine.update(
            snapshot: RuntimeSnapshot(
                configuration: .init(mappings: mappings, applicationPreferences: preferences)))
    }

    /// The names of the rules that ran so far.
    var fired: [String] {
        engine.executionQueue.sync {}
        return matches.names
    }

    /// Sends a modifier change and reports whether it reached the app unchanged.
    @discardableResult
    func modifier(_ keyCode: CGKeyCode, flags: UInt64, at offset: TimeInterval, marker: Int64 = 0) throws -> Bool {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true))
        event.type = .flagsChanged
        event.flags = CGEventFlags(rawValue: flags)
        event.timestamp = CGEventTimestamp((base + offset) * 1_000_000_000)
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        let result = engine.handle(type: .flagsChanged, event: event)
        return result?.takeUnretainedValue() === event && event.flags.rawValue == flags
            && event.getIntegerValueField(.keyboardEventKeycode) == Int64(keyCode)
    }

    /// Right ⌘ down and up; its device bit is 0x10.
    func tapRightCommand(at offset: TimeInterval, hold: TimeInterval = 0.1) throws {
        try modifier(54, flags: 0x10_0010, at: offset)
        try modifier(54, flags: 0, at: offset + hold)
    }
}

@Suite("Modifier taps through the event tap")
struct ModifierTapEventTests {
    private func rule(_ name: String = "Tap", _ key: ModifierTapKey = .rightCommand, count: Int = 1) -> Mapping {
        Mapping(
            name: name, isEnabled: true, trigger: .modifierTap(key, count: count),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"))
    }

    @Test("Modifier changes are observed only on request; everything else in the mask stays as it was")
    func mask() {
        let always: [UInt64] = [1, 2, 3, 4, 10, 11, 18, 19, 20, 29, 30, 31, 32]
        let expected = always.reduce(CGEventMask(0)) { $0 | 1 << $1 }
        #expect(KeyboardEngine.eventMask(for: []) == expected)
        #expect(KeyboardEngine.eventMask(for: .modifierChanges) == expected | 1 << 12)
        #expect(EventInterest(snapshot: RuntimeSnapshot(configuration: .init())) == [])
        #expect(
            EventInterest(snapshot: RuntimeSnapshot(configuration: .init(mappings: [rule()]))) == .modifierChanges)
    }

    @Test("Each of the eight keys fires from its own device bit, and both events reach the app")
    func everyKey() throws {
        let bits: [(ModifierTapKey, UInt64)] = [
            (.leftControl, 0x1), (.leftShift, 0x2), (.rightShift, 0x4), (.leftCommand, 0x8), (.rightCommand, 0x10),
            (.leftOption, 0x20), (.rightOption, 0x40), (.rightControl, 0x2000),
        ]
        #expect(Set(bits.map(\.0)) == Set(ModifierTapKey.allCases))
        for (key, bit) in bits {
            let harness = TapHarness([rule(key.displayName, key)])
            #expect(try harness.modifier(key.keyCode, flags: bit | 0x100, at: 0))
            #expect(harness.fired.isEmpty)
            #expect(try harness.modifier(key.keyCode, flags: 0x100, at: 0.1))
            #expect(harness.fired == [key.displayName])
        }
    }

    @Test("Hold and gap limits use the events' own times, not when the tap handled them")
    func timing() throws {
        let single = TapHarness([rule()])
        try single.tapRightCommand(at: 0, hold: 0.251)
        #expect(single.fired.isEmpty)
        try single.tapRightCommand(at: 0.5, hold: 0.25)
        #expect(single.fired == ["Tap"])
        let double = TapHarness([rule("Double", count: 2)])
        try double.tapRightCommand(at: 0)
        try double.tapRightCommand(at: 0.401)
        #expect(double.fired.isEmpty)
        try double.tapRightCommand(at: 0.8)
        #expect(double.fired == ["Double"])
        #expect(ModifierInputEvent.time(of: 99_500_000_000, now: 100) == 99.5)
        for unusable in [0, 70_000_000_000, 101_000_000_000] as [CGEventTimestamp] {
            #expect(ModifierInputEvent.time(of: unusable, now: 100) == 100)
        }
    }

    @Test("Changes without a device bit, with another modifier, or with fn never fire, and all pass through")
    func rejectedFlags() throws {
        let harness = TapHarness([rule()])
        let presses: [UInt64] = [0x10_0000, 0x10_0010 | 0x2, 0x10_0010 | 0x2000, 0x10_0010 | 0x80_0000]
        for (position, flags) in presses.enumerated() {
            let start = Double(position) * 0.4
            #expect(try harness.modifier(54, flags: flags, at: start))
            #expect(try harness.modifier(54, flags: 0, at: start + 0.1))
        }
        #expect(harness.fired.isEmpty)
        #expect(harness.script.queryCount == 0)
        // Caps Lock being on is not a held modifier; pressing it is an interruption.
        try harness.modifier(54, flags: 0x11_0010, at: 1.6)
        try harness.modifier(54, flags: 0x1_0000, at: 1.65)
        #expect(harness.fired == ["Tap"])
        try harness.modifier(54, flags: 0x10_0010, at: 1.7)
        #expect(try harness.modifier(57, flags: 0x11_0010, at: 1.72))
        try harness.modifier(54, flags: 0x1_0000, at: 1.75)
        #expect(harness.fired == ["Tap"])
    }

    @Test("Keys, clicks, and trackpad gestures cancel a tap; resting fingers don't")
    func interruptions() throws {
        let types: [UInt32] = [1, 2, 3, 4, 10, 11, 18, 30, 31, 32]
        for rawType in types + [19, 20, 29] {
            let harness = TapHarness([rule()])
            let type = try #require(CGEventType(rawValue: rawType))
            let isKey = type == .keyDown || type == .keyUp
            let event = try #require(
                isKey
                    ? CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: type == .keyDown)
                    : CGEvent(source: nil))
            try harness.modifier(54, flags: 0x10_0010, at: 0)
            #expect(harness.engine.handle(type: type, event: event) != nil)
            try harness.modifier(54, flags: 0, at: 0.1)
            #expect(harness.fired == (types.contains(rawType) ? [] : ["Tap"]))
        }
    }

    @Test("Secure Input, or a key, click, drag, or scroll since the press, vetoes the tap")
    func veto() throws {
        let harness = TapHarness([rule()])
        harness.script.setSecureInput(true)
        try harness.tapRightCommand(at: 0)
        #expect(harness.fired.isEmpty)
        #expect(harness.script.queryCount == 1)
        harness.script.setSecureInput(false)
        for type in ModifierTapVeto.activityTypes {
            harness.script.setSecondsSince(type, 0.05)
            try harness.tapRightCommand(at: 0.2)
            // Reading `fired` waits for the veto, which runs off the tap thread.
            #expect(harness.fired.isEmpty)
            harness.script.setSecondsSince(type, nil)
        }
        #expect(ModifierTapVeto.activityTypes.map(\.rawValue).sorted() == [1, 3, 6, 7, 10, 22, 25, 27])
        // Long before the press.
        harness.script.setSecondsSince(.scrollWheel, 600)
        try harness.tapRightCommand(at: 0.4)
        #expect(harness.fired == ["Tap"])
        let boundary = VetoScript()
        boundary.setSecondsSince(.keyDown, 0.4)
        #expect(boundary.veto.blocksTap(startedAgo: 0.4))
        #expect(!boundary.veto.blocksTap(startedAgo: 0.39))
    }

    @Test("Paused, or in an app where KeyFlow pauses, taps do nothing and still reach the app")
    func pausedAndSuspended() throws {
        var preferences = ApplicationPreferences.default
        preferences.suspendedApplications = ["com.example.Game"]
        let harness = TapHarness([rule()], preferences: preferences)
        harness.engine.setPaused(true)
        #expect(try harness.modifier(54, flags: 0x10_0010, at: 0))
        harness.engine.setPaused(false)
        #expect(try harness.modifier(54, flags: 0, at: 0.1))
        harness.engine.setFrontmostApplication("com.example.Game")
        try harness.tapRightCommand(at: 0.2)
        #expect(harness.fired.isEmpty)
        harness.engine.setFrontmostApplication(nil)
        try harness.tapRightCommand(at: 0.4)
        #expect(harness.fired == ["Tap"])
        #expect(harness.script.queryCount == 1)
    }

    @Test("A new configuration, an app switch, a reset, or a disabled tap forgets half a double tap")
    func forgetting() throws {
        let rules = [rule("Double", count: 2)]
        let disabled = try #require(CGEvent(source: nil))
        let interruptions: [(KeyboardEngine) -> Void] = [
            { $0.update(snapshot: RuntimeSnapshot(configuration: .init(mappings: rules))) },
            { $0.setFrontmostApplication("com.example.NamedByNoRule") },
            { $0.resetTransientState() },
            { _ = $0.handle(type: .tapDisabledByTimeout, event: disabled) },
        ]
        for interrupt in interruptions {
            let harness = TapHarness(rules)
            try harness.tapRightCommand(at: 0)
            interrupt(harness.engine)
            try harness.tapRightCommand(at: 0.2)
            #expect(harness.fired.isEmpty)
            try harness.tapRightCommand(at: 0.4)
            #expect(harness.fired == ["Double"])
        }
    }

    @Test("Events KeyFlow posts itself neither make nor break a tap")
    func syntheticEvents() throws {
        let harness = TapHarness([rule()])
        #expect(try harness.modifier(54, flags: 0x10_0010, at: 0, marker: TapHarness.marker))
        #expect(try harness.modifier(54, flags: 0, at: 0.1))
        #expect(harness.fired.isEmpty)
        try harness.modifier(54, flags: 0x10_0010, at: 0.3)
        let key = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
        key.setIntegerValueField(.eventSourceUserData, value: TapHarness.marker)
        #expect(harness.engine.handle(type: .keyDown, event: key) != nil)
        try harness.modifier(54, flags: 0, at: 0.4)
        #expect(harness.fired == ["Tap"])
    }
}

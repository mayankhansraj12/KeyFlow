import CoreGraphics
import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

private final class FakeKeyRemapApplier: KeyRemapApplying {
    var mappings: [[String: Int]]
    var refuses = false
    private(set) var writes = 0

    init(mappings: [[String: Int]] = []) { self.mappings = mappings }

    func currentMappings() -> [[String: Int]] { mappings }

    func setMappings(_ mappings: [[String: Int]]) -> Bool {
        guard !refuses else { return false }
        writes += 1
        self.mappings = mappings
        return true
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

@MainActor
@Suite("Hyper Key mapping", .serialized)
struct HyperKeyAppTests {
    private func defaults() throws -> UserDefaults {
        let name = "keyflow.hyper.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private let other: [String: Int] = [
        HyperKeyRemapper.sourceKey: 0x7_0000_0004, HyperKeyRemapper.destinationKey: 0x7_0000_0005,
    ]

    @Test("The mapping merges with others, is applied once, and removing takes only ours")
    func applyAndRemove() throws {
        let applier = FakeKeyRemapApplier(mappings: [other])
        let remapper = HyperKeyRemapper(applier: applier, defaults: try defaults())
        remapper.setActive(true)
        remapper.setActive(true)
        #expect(remapper.status == .active)
        #expect(applier.mappings.count == 2)
        #expect(applier.writes == 1)
        remapper.setActive(false)
        #expect(remapper.status == .off)
        #expect(applier.mappings == [other])
    }

    @Test("Another Caps Lock remap is never overwritten, and refusals are reported")
    func conflictsAndFailures() throws {
        let capsToControl: [String: Int] = [
            HyperKeyRemapper.sourceKey: HyperKeyRemapper.capsLockUsage, HyperKeyRemapper.destinationKey: 0x7_0000_00E0,
        ]
        let taken = FakeKeyRemapApplier(mappings: [capsToControl])
        let conflicted = HyperKeyRemapper(applier: taken, defaults: try defaults())
        conflicted.setActive(true)
        #expect(conflicted.status == .conflict)
        #expect(taken.mappings == [capsToControl])
        let refusing = FakeKeyRemapApplier()
        refusing.refuses = true
        let failed = HyperKeyRemapper(applier: refusing, defaults: try defaults())
        failed.setActive(true)
        #expect(failed.status == .failed)
    }

    @Test("After a crash with the mapping applied, launch takes it away when Hyper is off")
    func reconcile() throws {
        let store = try defaults()
        let applier = FakeKeyRemapApplier()
        HyperKeyRemapper(applier: applier, defaults: store).setActive(true)
        let afterCrash = HyperKeyRemapper(applier: applier, defaults: store)
        afterCrash.reconcile(enabled: true)
        #expect(applier.mappings.count == 1)
        afterCrash.reconcile(enabled: false)
        #expect(applier.mappings.isEmpty)
    }

    @Test("The model applies the mapping only while Hyper is on and KeyFlow isn't paused")
    func followsPause() async throws {
        let model = await makeRenderModel()
        let applier = FakeKeyRemapApplier()
        let remapper = HyperKeyRemapper(applier: applier, defaults: try defaults())
        model.installHyperKey(remapper)
        #expect(remapper.status == .off)
        model.setHyperKey(HyperKeySettings(isEnabled: true))
        #expect(remapper.status == .active)
        model.setPaused(true)
        #expect(remapper.status == .off)
        model.setPaused(false)
        #expect(remapper.status == .active)
        model.setHyperKey(.default)
        #expect(applier.mappings.isEmpty)
    }

    @Test("The tap posts Escape for a tap and drops a Hyper the keyboard says isn't down")
    func tapIntegration() throws {
        let tapped = Flag()
        let physicallyDown = Flag()
        let engine = KeyboardEngine(
            syntheticMarker: 9_830, onMatch: { _ in }, onStatus: { _ in }, onGestureClick: { _, _ in false },
            hyperKeyIsDown: { physicallyDown.isSet }, postHyperTap: { tapped.isSet = true })
        var preferences = ApplicationPreferences.default
        preferences.hyperKey = HyperKeySettings(isEnabled: true)
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(applicationPreferences: preferences)))
        func key(_ code: CGKeyCode, down: Bool) throws -> CGEvent {
            try #require(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down))
        }
        #expect(engine.handle(type: .keyDown, event: try key(79, down: true)) == nil)
        #expect(engine.handle(type: .keyUp, event: try key(79, down: false)) == nil)
        let deadline = ContinuousClock.now + .seconds(5)
        while !tapped.isSet, ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.005) }
        #expect(tapped.isSet)
        #expect(engine.handle(type: .keyDown, event: try key(79, down: true)) == nil)
        #expect(engine.handle(type: .keyDown, event: try key(38, down: true)) != nil)
    }
}

/// Render checks run in the serial render pass (see Scripts/test.sh).
@MainActor
@Suite("Hyper Key rendering", .serialized)
struct HyperKeyRenderTests {
    @Test("The Hyper Key page and every status render in every variant")
    func renders() async throws {
        let model = await makeRenderModel()
        let name = "keyflow.hyper.render.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let remapper = HyperKeyRemapper(applier: FakeKeyRemapApplier(), defaults: defaults)
        let page = HyperKeyView().environmentObject(model).environment(\.hyperKeyRemapper, remapper)
        for variant in renderVariants {
            #expect(renderedFittingSize(of: page, size: variant.size, appearance: variant.appearance).height > 0)
        }
        let statuses: [HyperKeyRemapper.Status] = [.off, .active, .conflict, .failed]
        #expect(Set(statuses.map { HyperKeyPresentation.status($0).title }).count == statuses.count)
    }
}

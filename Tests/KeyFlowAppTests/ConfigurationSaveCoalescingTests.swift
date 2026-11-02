import AppKit
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Configuration save coalescing and termination", .serialized)
@MainActor
struct ConfigurationSaveCoalescingTests {
    @Test("A continuous control writes once with the latest state instead of once per tick")
    func continuousEditsCoalesce() async throws {
        let store = ScriptedConfigurationStore()
        let model = makePersistenceModel(store: store, saveDelay: .seconds(60))
        await model.startIfNeeded()

        for step in 0..<30 {
            model.setVolumeAdjustmentSpeed(0.5 + Double(step) * 0.05)
        }

        #expect(model.revision == 30)
        #expect(model.hasPendingConfigurationSave)
        #expect(await store.saves.isEmpty)
        await model.flushPendingConfigurationSave()
        let saves = await store.saves
        #expect(saves.map(\.revision) == [30])
        #expect(saves.last?.gestureSettings.volumePreferences.speedMultiplier == 0.5 + 29 * 0.05)
        #expect(!model.hasPendingConfigurationSave)
    }

    @Test("A coalesced edit is written after the delay without an explicit flush")
    func coalescedEditIsWrittenAfterDelay() async throws {
        let store = ScriptedConfigurationStore()
        let model = makePersistenceModel(store: store, saveDelay: .milliseconds(30))
        await model.startIfNeeded()

        model.setMenuBarIconStyle(.pointer)
        model.setMenuBarIconStyle(.pointUp)

        try await waitUntil { await !store.saves.isEmpty }
        let saves = await store.saves
        #expect(saves.count == 1)
        #expect(saves.last?.applicationPreferences.menuBarIconStyle == .pointUp)
    }

    @Test("Appearance-only edits do not rebuild the runtime snapshot")
    func appearanceEditsSkipRuntimeRepublish() async {
        let runtime = MockRuntimeController()
        let model = makePersistenceModel(store: ScriptedConfigurationStore(), runtime: runtime)
        await model.startIfNeeded()
        #expect(runtime.snapshots.count == 1)

        model.updateVolumeHUDAppearance { $0.accent = .green }
        model.setVolumeHUDPercentageAlignment(.center)
        model.updateWindowSwitcherPreferences { $0.cardSize = .large }
        model.setMenuBarIconStyle(.pointer)
        #expect(runtime.snapshots.count == 1)

        model.setVolumeAdjustmentSpeed(2)
        #expect(runtime.snapshots.count == 2)
        #expect(runtime.snapshots.last?.volumePreferences.speedMultiplier == 2)
        #expect(runtime.snapshots.last?.revision == model.revision)
    }

    @Test("Quitting waits for a pending save before terminating")
    func terminationFlushesPendingSave() async {
        let store = ScriptedConfigurationStore()
        let model = makePersistenceModel(store: store, saveDelay: .seconds(60))
        let delegate = KeyFlowApplicationDelegate(model: model)
        await model.startIfNeeded()
        model.setMenuBarIconStyle(.pointer)
        let replies = TerminationReplies()

        let reply = delegate.requestTermination { replies.values.append($0) }

        #expect(reply == .terminateLater)
        await delegate.terminationTask?.value
        #expect(replies.values == [true])
        #expect(await store.saves.last?.applicationPreferences.menuBarIconStyle == .pointer)
    }

    @Test("Quitting without pending saves terminates immediately")
    func terminationWithoutPendingSave() async {
        let model = makePersistenceModel(store: ScriptedConfigurationStore(), saveDelay: .seconds(60))
        let delegate = KeyFlowApplicationDelegate(model: model)
        await model.startIfNeeded()
        let replies = TerminationReplies()

        let reply = delegate.requestTermination { replies.values.append($0) }

        #expect(reply == .terminateNow)
        #expect(delegate.terminationTask == nil)
        #expect(replies.values.isEmpty)
    }

    @Test("A stuck save cannot block quitting forever")
    func terminationTimesOut() async throws {
        let store = ScriptedConfigurationStore()
        let model = makePersistenceModel(store: store)
        let delegate = KeyFlowApplicationDelegate(model: model)
        await model.startIfNeeded()
        await store.holdSaves(true)
        model.setMenuBarIconStyle(.pointer)
        try await waitUntil { await store.isSaveWaiting }
        let replies = TerminationReplies()

        let reply = delegate.requestTermination(timeout: .milliseconds(50)) { replies.values.append($0) }

        #expect(reply == .terminateLater)
        await delegate.terminationTask?.value
        #expect(replies.values == [true])
        await store.holdSaves(false)
        await model.flushPendingConfigurationSave()
        #expect(await store.saves.count == 1)
    }

    @Test("Relaunching writes pending edits before starting the new instance")
    func relaunchFlushesPendingEdits() async throws {
        let store = ScriptedConfigurationStore()
        let presentation = RecordingApplicationPresentation()
        let model = makePersistenceModel(store: store, presentation: presentation, saveDelay: .seconds(60))
        await model.startIfNeeded()
        model.setHiddenFromDock(true)
        #expect(presentation.preparedValues == [false])

        model.relaunchToApplyDockVisibility()

        try await waitUntil { presentation.relaunchCount == 1 }
        #expect(await store.saves.first?.applicationPreferences.hideFromDock == true)
        #expect(presentation.preparedValues.first == false)
        #expect(presentation.preparedValues.dropFirst().allSatisfy { $0 })
        #expect(presentation.preparedValues.count > 1)
    }
}

@MainActor
private final class TerminationReplies {
    var values: [Bool] = []
}

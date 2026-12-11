import AppKit
import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Sequences and links", .serialized)
struct AutomationTests {
    private func sequence(
        _ name: String = "Seq", steps: [ActionStep], concurrency: SequenceConcurrency = .ignoreWhileRunning
    )
        -> ActionSequence
    {
        ActionSequence(name: name, steps: steps, concurrency: concurrency)
    }

    @Test("The runner performs steps in order, honours waits, and stops at the first failure")
    func runnerOrder() async throws {
        let runner = SequenceRunner(sleep: { _ in })
        var performed: [ActionKind] = []
        let steps = [
            ActionStep(action: .init(kind: .playPause, value: "")),
            ActionStep(
                action: .init(kind: .toggleMute, value: ""), delayBeforeMilliseconds: 200),
        ]
        try await runner.run(sequence(steps: steps)) { performed.append($0.kind) }
        #expect(performed == [.playPause, .toggleMute])
        await #expect(throws: SequenceRunner.RunError.stopped(step: 1, of: 2, "boom")) {
            try await runner.run(sequence(steps: steps)) { _ in throw TestFailure("boom") }
        }
        #expect(runner.runningCount == 0)
    }

    @Test("A repeat is ignored or restarts, at most four run at once, and cancelling stops them")
    func runnerConcurrency() async throws {
        let gate = AsyncGate()
        let runner = SequenceRunner(sleep: { _ in await gate.wait() })
        let slow = [ActionStep(action: .init(kind: .playPause, value: ""), delayBeforeMilliseconds: 100)]
        let first = sequence("First", steps: slow)
        var count = 0
        let task = Task { try await runner.run(first) { _ in count += 1 } }
        while !runner.isRunning(first.id) { await Task.yield() }
        try await runner.run(first) { _ in count += 1 }
        let others = (0..<3).map { sequence("Other \($0)", steps: slow) }
        let tasks = others.map { other in Task { try await runner.run(other) { _ in } } }
        while runner.runningCount < 4 { await Task.yield() }
        await #expect(throws: SequenceRunner.RunError.tooManyRunning) {
            try await runner.run(sequence("Fifth", steps: slow)) { _ in }
        }
        runner.cancelAll()
        await gate.open()
        try await task.value
        for other in tasks { try await other.value }
        #expect(count <= 1)
        #expect(runner.runningCount == 0)
        #expect(SequenceRunner.RunError.missingSequence.errorDescription?.isEmpty == false)
    }

    @Test("The executor inserts text and runs a sequence it can find")
    func executorRouting() async throws {
        let text = RecordingTextInserter()
        let keys = RecordingKeystrokePoster()
        let executor = ActionExecutor(
            syntheticMarker: 42,
            audioController: SystemAudioController(hardware: ActionAreaAudioHardware(volume: 0.5, isMuted: false)),
            mediaKeyController: RecordingMediaKeys(),
            volumeHUD: ActionAreaVolumeHUD(),
            performers: ActionPerformers(
                keystrokes: keys, opener: RecordingResourceOpener(), shortcuts: RecordingShortcutsRunner(),
                systemCommands: RecordingSystemCommands(), keepAwake: SystemKeepAwakeController(), text: text)
        )
        try await executor.execute(.init(kind: .insertText, value: "Hello"))
        #expect(text.inserted == ["Hello"])
        let stroke = KeyStroke(keyCode: 9, modifiers: [.command])
        let seq = sequence(steps: [
            ActionStep(action: .init(kind: .insertText, value: "A")),
            ActionStep(action: .init(kind: .sendKeystroke, value: "", keyStroke: stroke)),
        ])
        executor.sequenceLookup = { $0 == seq.id ? seq : nil }
        try await executor.execute(.init(kind: .runSequence, value: seq.id.uuidString))
        #expect(text.inserted == ["Hello", "A"])
        #expect(keys.posted == [stroke])
        await #expect(throws: SequenceRunner.RunError.missingSequence) {
            try await executor.execute(.init(kind: .runSequence, value: UUID().uuidString))
        }
        text.failure = .secureInput
        await #expect(throws: InsertTextError.secureInput) {
            try await executor.execute(.init(kind: .insertText, value: "x"))
        }
        executor.cancelRunningSequences()
        #expect(executor.runningSequenceCount == 0)
    }

    @Test("Links run only allowed sequences, only when on, and resume only a link pause")
    func router() async throws {
        let model = await makeRenderModel()
        let router = ExternalTriggerRouter(clock: { 0 })
        let created = try #require(model.addSequence(named: "Allowed"))
        var allowed = created
        allowed.allowsExternalTrigger = true
        model.updateSequence(allowed)
        let blocked = try #require(model.addSequence(named: "Blocked"))
        let run = try #require(URL(string: ExternalTriggerCommand.runURL(for: allowed.id)))
        #expect(await router.handle(run, model: model) == .ignored(.disabled))
        model.setExternalTriggersEnabled(true)
        #expect(
            await router.handle(try #require(URL(string: "https://example.com")), model: model)
                == .ignored(.notAKeyFlowLink))
        #expect(await router.handle(run, model: model) == .ran(allowed.id))
        #expect(model.activities.first?.trigger == "Triggered externally")
        let blockedURL = try #require(URL(string: ExternalTriggerCommand.runURL(for: blocked.id)))
        #expect(await router.handle(blockedURL, model: model) == .ignored(.notAllowed))
        let unknown = try #require(URL(string: ExternalTriggerCommand.runURL(for: UUID())))
        #expect(await router.handle(unknown, model: model) == .ignored(.unknownSequence))
        _ = await router.handle(blockedURL, model: model)
        _ = await router.handle(blockedURL, model: model)
        let pauseURL = try #require(URL(string: "keyflow://pause"))
        let limited = await router.handle(pauseURL, model: model)
        #expect(limited == .ignored(.rateLimited))
        let later = ExternalTriggerRouter(clock: { 10 })
        model.setPaused(true)
        #expect(
            await later.handle(try #require(URL(string: "keyflow://resume")), model: model)
                == .ignored(.notPausedByLink))
        #expect(model.isPaused)
        model.setPaused(false)
        #expect(await later.handle(try #require(URL(string: "keyflow://pause")), model: model) == .paused)
        #expect(await later.handle(run, model: model) == .ignored(.keyFlowPaused))
        #expect(await later.handle(try #require(URL(string: "keyflow://resume")), model: model) == .resumed)
        #expect(!model.isPaused)
        #expect(router.acceptedCount >= 1 && router.droppedCount >= 1)
        model.deleteSequence(id: blocked.id)
        #expect(model.automation.sequence(id: blocked.id) == nil)
    }
}

/// Render checks run in the serial render pass (see Scripts/test.sh).
@MainActor
@Suite("Sequences rendering", .serialized)
struct AutomationRenderTests {
    @Test("The Sequences page and editor render in every variant")
    func renders() async {
        let model = await makeRenderModel()
        model.addSequence(named: "Morning")
        var sequence = ActionSequence(
            name: "Typing",
            steps: [
                ActionStep(action: .init(kind: .insertText, value: "Hello")),
                ActionStep(action: .init(kind: .playPause, value: ""), delayBeforeMilliseconds: 500),
            ])
        sequence.allowsExternalTrigger = true
        let page = SequencesView().environmentObject(model)
        let editor = SequenceEditorView(sequence: sequence, onSave: { _ in })
        let picker = SettingsSection {
            ActionEditorRows(
                action: .init(kind: .runSequence, value: UUID().uuidString), family: .keyboard, onChange: { _ in })
        }
        .environment(\.availableSequences, model.automation.sequences)
        for variant in renderVariants {
            #expect(renderedFittingSize(of: page, size: variant.size, appearance: variant.appearance).height > 0)
            #expect(renderedFittingSize(of: editor, size: variant.size, appearance: variant.appearance).height > 0)
            #expect(renderedFittingSize(of: picker, size: variant.size, appearance: variant.appearance).height > 0)
        }
    }
}

private struct TestFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Holds every waiter until opened.
private actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters.removeAll()
    }
}

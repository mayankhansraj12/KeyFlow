import AppKit
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Shortcut recording regressions")
struct ShortcutRecordingRegressionTests {
    @Test("KB-3: the recorder rejects bare and Shift-only chords with an explanation and keeps Esc as cancel")
    func recorderRejectsBareKeys() {
        let rejected: [(UInt16, ModifierKeys)] = [
            (49, []), (40, [.shift]), (36, [.function]), (0, [.shift, .function]),
        ]
        for (keyCode, modifiers) in rejected {
            guard case let .reject(reason) = ShortcutRecordingDecision.evaluate(keyCode: keyCode, modifiers: modifiers)
            else {
                Issue.record("Key \(keyCode) without ⌘, ⌃ or ⌥ was not rejected")
                continue
            }
            #expect(reason.contains("⌘, ⌃ or ⌥"))
            #expect(reason.contains("Esc"))
        }

        #expect(ShortcutRecordingDecision.evaluate(keyCode: 53, modifiers: []) == .cancel)
        #expect(ShortcutRecordingDecision.evaluate(keyCode: 53, modifiers: [.command]) == .cancel)
        #expect(
            ShortcutRecordingDecision.evaluate(keyCode: 40, modifiers: [.command, .option])
                == .capture(40, [.command, .option]))
        #expect(ShortcutRecordingDecision.evaluate(keyCode: 49, modifiers: [.control]) == .capture(49, [.control]))
        #expect(ShortcutRecordingDecision.evaluate(keyCode: 96, modifiers: [.function]) == .capture(96, [.function]))
    }

    @Test("KB-8: recording ends after its timeout and mappings resume")
    func recordingTimesOut() async {
        let harness = ActionAreaModelHarness()
        let model = harness.model
        model.shortcutRecordingGuard = ShortcutRecordingGuard(
            timeout: .milliseconds(30),
            notificationCenter: NotificationCenter()
        )

        model.setRecording(true)
        #expect(model.isRecording)
        #expect(harness.runtime.pausedValues.last == true)

        #expect(await actionAreaWaitUntil { !model.isRecording })
        #expect(harness.runtime.pausedValues.last == false)
        #expect(!model.shortcutRecordingGuard.isArmed)
    }

    @Test("KB-8: recording ends when KeyFlow resigns active, without overriding a global pause")
    func recordingEndsOnResignActive() async {
        let harness = ActionAreaModelHarness()
        let model = harness.model
        let center = NotificationCenter()
        model.shortcutRecordingGuard = ShortcutRecordingGuard(timeout: .seconds(60), notificationCenter: center)
        model.setPaused(true)

        model.setRecording(true)
        center.post(name: NSApplication.didResignActiveNotification, object: nil)

        #expect(await actionAreaWaitUntil { !model.isRecording })
        #expect(model.isPaused)
        #expect(harness.runtime.pausedValues.last == true)
        #expect(!model.shortcutRecordingGuard.isArmed)
    }

    @Test("KB-8: finishing a recording disarms the timeout so it cannot end a later session early")
    func finishedRecordingDisarmsTimeout() async throws {
        let harness = ActionAreaModelHarness()
        let model = harness.model
        let center = NotificationCenter()
        model.shortcutRecordingGuard = ShortcutRecordingGuard(timeout: .milliseconds(80), notificationCenter: center)

        model.setRecording(true)
        model.setRecording(false)
        #expect(!model.shortcutRecordingGuard.isArmed)

        center.post(name: NSApplication.didResignActiveNotification, object: nil)
        try await Task.sleep(for: .milliseconds(120))
        model.setRecording(true)
        #expect(model.isRecording)
        #expect(model.shortcutRecordingGuard.isArmed)
        model.setRecording(false)
        #expect(harness.runtime.pausedValues.suffix(4) == [true, false, true, false])
    }
}

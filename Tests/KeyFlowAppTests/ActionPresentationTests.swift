import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Action presentation")
struct ActionPresentationTests {
    @Test("Summaries name what each action does and flag missing arguments")
    func summaries() {
        let cases: [(ActionDefinition, String, Bool)] = [
            (
                .init(kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 9, modifiers: [.command])),
                "Press ⌘V", false
            ),
            (.init(kind: .sendKeystroke, value: ""), "Record Keys to Press", true),
            (.init(kind: .openLink, value: "https://www.example.com/docs"), "Open example.com", false),
            (.init(kind: .openLink, value: "mailto:a@example.com"), "Open mailto:a@example.com", false),
            (.init(kind: .openFile, value: "/Users/someone/Notes.txt"), "Open Notes.txt", false),
            (.init(kind: .openFile, value: ""), "Choose a File or Folder", true),
            (.init(kind: .mediaControl, value: "nextTrack"), "Next Track", false),
            (.init(kind: .systemControl, value: "lockScreen"), "Lock Screen", false),
            (.init(kind: .systemControl, value: ""), "Choose a System Control", true),
            (.init(kind: .runShortcut, value: "Focus"), "Run “Focus”", false),
            (.init(kind: .launchApplication, value: ""), "Choose an App", true),
            (.init(kind: .launchApplication, value: "/Applications/Example.app"), "Open Example", false),
            (.init(kind: .toggleMute, value: ""), "Mute / Unmute", false),
        ]
        for (action, title, incomplete) in cases {
            let summary = ActionPresentation.summary(for: action)
            #expect(summary.title == title)
            #expect(summary.isIncomplete == incomplete)
            #expect(!summary.symbolName.isEmpty)
        }
    }

    @Test("A newly chosen kind starts with a default command or an empty argument")
    func initialActions() {
        #expect(ActionPresentation.initialAction(for: .mediaControl).value == "nextTrack")
        #expect(ActionPresentation.initialAction(for: .systemControl).value == "lockScreen")
        #expect(ActionPresentation.initialAction(for: .openLink).value.isEmpty)
        #expect(ActionPresentation.initialAction(for: .sendKeystroke).keyStroke == nil)
    }

    @Test("Shortcut status treats a missing action argument as setup, not an error")
    func shortcutStatus() {
        var mapping = Mapping.newMapping()
        mapping.trigger.keyCode = 1
        mapping.trigger.modifiers = [.control, .option]
        mapping.action = .init(kind: .sendKeystroke, value: "")
        #expect(ShortcutPresentation.status(for: mapping, hasConflict: false) == .incomplete)
        mapping.action.keyStroke = KeyStroke(keyCode: 9, modifiers: [.command])
        mapping.isEnabled = true
        #expect(ShortcutPresentation.status(for: mapping, hasConflict: false) == .on)
    }

    @Test("Recording keys to press accepts plain keys but not modifiers alone")
    func keystrokeRecording() {
        #expect(ShortcutRecordingDecision.evaluate(keyCode: 36, modifiers: [], purpose: .keystroke) == .capture(36, []))
        guard case .reject = ShortcutRecordingDecision.evaluate(keyCode: 56, modifiers: [.shift], purpose: .keystroke)
        else {
            Issue.record("A modifier key alone must be rejected")
            return
        }
        #expect(ShortcutRecordingDecision.evaluate(keyCode: 53, modifiers: [], purpose: .keystroke) == .cancel)
        guard case .reject = ShortcutRecordingDecision.evaluate(keyCode: 36, modifiers: []) else {
            Issue.record("A shortcut trigger still needs a modifier")
            return
        }
    }

    @Test("The shortcut library loads names once and reports missing shortcuts after a load")
    func shortcutLibrary() async {
        let runner = RecordingShortcutsRunner()
        let store = ShortcutLibraryStore(runner: runner)
        #expect(!store.isMissing("Gone"))
        store.loadIfNeeded()
        let deadline = ContinuousClock.now + .seconds(10)
        while store.names.isEmpty, ContinuousClock.now < deadline { await Task.yield() }
        #expect(store.names == ["Morning Routine", "Focus"])
        #expect(store.isMissing("Gone"))
        #expect(!store.isMissing("Focus"))
        #expect(!store.isMissing(""))
    }
}

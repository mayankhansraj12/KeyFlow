import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Action library execution", .serialized)
struct ActionLibraryExecutionTests {
    private struct Fixture {
        let executor: ActionExecutor
        let keystrokes: RecordingKeystrokePoster
        let opener: RecordingResourceOpener
        let shortcuts: RecordingShortcutsRunner
        let commands: RecordingSystemCommands
        let media: RecordingMediaKeys
    }

    private func makeFixture() -> Fixture {
        let keystrokes = RecordingKeystrokePoster()
        let opener = RecordingResourceOpener()
        let shortcuts = RecordingShortcutsRunner()
        let commands = RecordingSystemCommands()
        let media = RecordingMediaKeys()
        let executor = ActionExecutor(
            syntheticMarker: 42,
            audioController: SystemAudioController(hardware: ActionAreaAudioHardware(volume: 0.5, isMuted: false)),
            mediaKeyController: media,
            volumeHUD: ActionAreaVolumeHUD(),
            screenshots: ScreenshotActionExecutor(
                system: ActionAreaScreenshotSystem(
                    configuration: SystemScreenshotSettings.configuration(location: "/nonexistent-keyflow-tests")
                )
            ),
            performers: ActionPerformers(
                keystrokes: keystrokes,
                opener: opener,
                shortcuts: shortcuts,
                systemCommands: commands,
                keepAwake: SystemKeepAwakeController(),
                text: RecordingTextInserter()
            )
        )
        return Fixture(
            executor: executor, keystrokes: keystrokes, opener: opener, shortcuts: shortcuts, commands: commands,
            media: media)
    }

    @Test("Each library action reaches its performer with its argument")
    func routing() async throws {
        let fixture = makeFixture()
        let stroke = KeyStroke(keyCode: 9, modifiers: [.command, .shift])
        fixture.opener.existingPaths = ["/Users/someone/Documents"]
        try await fixture.executor.execute(.init(kind: .sendKeystroke, value: "", keyStroke: stroke))
        try await fixture.executor.execute(.init(kind: .openLink, value: "https://example.com"))
        try await fixture.executor.execute(.init(kind: .openFile, value: "/Users/someone/Documents"))
        try await fixture.executor.execute(.init(kind: .mediaControl, value: MediaCommand.previousTrack.rawValue))
        try await fixture.executor.execute(.init(kind: .systemControl, value: SystemCommand.showDesktop.rawValue))
        try await fixture.executor.execute(.init(kind: .runShortcut, value: " Focus "))

        #expect(fixture.keystrokes.posted == [stroke])
        #expect(
            fixture.opener.opened.map(\.absoluteString) == ["https://example.com", "file:///Users/someone/Documents"])
        #expect(fixture.media.commands == [.previousTrack])
        #expect(fixture.commands.performed == [.showDesktop])
        #expect(fixture.shortcuts.ranNames == ["Focus"])
    }

    @Test("Bad arguments and missing files fail without opening anything")
    func failures() async {
        let fixture = makeFixture()
        let failing: [(ActionDefinition, ActionExecutionError)] = [
            (.init(kind: .sendKeystroke, value: ""), .eventCreationFailed),
            (.init(kind: .openLink, value: "javascript:alert(1)"), .invalidArgument),
            (.init(kind: .openFile, value: "relative/path"), .invalidArgument),
            (.init(kind: .openFile, value: "/missing/file"), .fileNotFound),
            (.init(kind: .mediaControl, value: "louder"), .invalidArgument),
            (.init(kind: .systemControl, value: "reboot"), .invalidArgument),
            (.init(kind: .runShortcut, value: ""), .invalidArgument),
        ]
        for (action, expected) in failing {
            await #expect(throws: expected) { try await fixture.executor.execute(action) }
        }
        #expect(fixture.opener.opened.isEmpty)
        #expect(ActionExecutionError.fileNotFound.errorDescription?.isEmpty == false)
        #expect(ActionExecutionError.invalidArgument.errorDescription?.isEmpty == false)
    }

    @Test("A repeat of a link that is still opening is ignored rather than queued")
    func exclusiveRepeats() async throws {
        let fixture = makeFixture()
        fixture.opener.holdsOpen = true
        let action = ActionDefinition(kind: .openLink, value: "https://example.com")
        let first = Task { try await fixture.executor.execute(action) }
        while fixture.opener.gate == nil { await Task.yield() }
        try await fixture.executor.execute(action)
        #expect(fixture.opener.opened.count == 1)
        fixture.opener.holdsOpen = false
        fixture.opener.release()
        try await first.value
        try await fixture.executor.execute(action)
        #expect(fixture.opener.opened.count == 2)
    }

    @Test("System commands use their documented routes")
    func systemCommandRoutes() async throws {
        let keystrokes = RecordingKeystrokePoster()
        let opener = RecordingResourceOpener()
        let processes = ScriptedProcessRunner()
        let microphone = RecordingMicrophone()
        let keepAwake = RecordingKeepAwake()
        let performer = SystemCommandPerformer(
            keystrokes: keystrokes, opener: opener, processes: processes, microphone: microphone,
            keepAwake: keepAwake)
        for command in SystemCommand.allCases {
            try await performer.perform(command)
        }
        #expect(keystrokes.posted == [KeyStroke(keyCode: 12, modifiers: [.control, .command])])
        #expect(opener.opened == [SystemCommandPerformer.missionControl, SystemCommandPerformer.screenSaver])
        #expect(
            processes.invocations.map(\.0) == [
                "/usr/bin/pmset", "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control",
            ])
        #expect(processes.invocations.map(\.1) == [["displaysleepnow"], ["1"]])
        #expect(microphone.isMuted)
        #expect(keepAwake.isKeepingAwake)

        processes.result = ProcessResult(status: 1, output: Data(), timedOut: false)
        await #expect(throws: SystemCommandError.failed(.sleepDisplay)) { try await performer.perform(.sleepDisplay) }
        keystrokes.succeeds = false
        await #expect(throws: SystemCommandError.failed(.lockScreen)) { try await performer.perform(.lockScreen) }
        microphone.failure = .muteUnsupported
        await #expect(throws: MicrophoneMuteError.muteUnsupported) {
            try await performer.perform(.toggleMicrophoneMute)
        }
        #expect(SystemCommandError.failed(.lockScreen).errorDescription?.contains("Lock Screen") == true)
        #expect(MicrophoneMuteError.noInputDevice.errorDescription?.isEmpty == false)
    }

    @Test("The Shortcuts runner reports failures and timeouts and parses names")
    func shortcutsRunner() async throws {
        let processes = ScriptedProcessRunner()
        let runner = SystemShortcutsRunner(processes: processes)
        try await runner.run(named: "Focus")
        #expect(processes.invocations.last?.1 == ["run", "Focus"])
        processes.result = ProcessResult(
            status: 0, output: Data("Focus\n\nMorning Routine\nFocus\n".utf8), timedOut: false)
        #expect(try await runner.shortcutNames() == ["Focus", "Morning Routine"])
        processes.result = ProcessResult(status: 1, output: Data(), timedOut: false)
        await #expect(throws: ShortcutsRunnerError.failed(1)) { try await runner.run(named: "Missing") }
        processes.result = ProcessResult(status: 15, output: Data(), timedOut: true)
        await #expect(throws: ShortcutsRunnerError.timedOut) { try await runner.run(named: "Slow") }
        #expect(ShortcutsRunnerError.timedOut.errorDescription?.isEmpty == false)
    }

    @Test("The process runner captures output, and stops a child at its timeout")
    func processRunner() async throws {
        let runner = SystemProcessRunner()
        let echo = try await runner.run(
            URL(fileURLWithPath: "/bin/echo"), arguments: ["keyflow"], timeout: .seconds(10), capturesOutput: true)
        #expect(echo.status == 0)
        #expect(
            String(decoding: echo.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "keyflow")
        let start = ContinuousClock.now
        let slow = try await runner.run(
            URL(fileURLWithPath: "/bin/sleep"), arguments: ["5"], timeout: .milliseconds(200), capturesOutput: false)
        #expect(slow.timedOut)
        #expect(ContinuousClock.now - start < .seconds(4))
    }

    @Test("Keystroke modifiers map to exactly the matching event flags")
    func modifierFlags() {
        #expect(ModifierKeys([.command, .shift]).cgEventFlags == [.maskCommand, .maskShift])
        #expect(
            ModifierKeys([.option, .control, .function]).cgEventFlags == [
                .maskAlternate, .maskControl, .maskSecondaryFn,
            ])
        #expect(ModifierKeys([]).cgEventFlags.isEmpty)
    }
}

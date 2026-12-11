import AppKit
import Foundation
import KeyFlowCore

/// Performs System Control actions.
@MainActor
protocol SystemCommandPerforming: AnyObject {
    func perform(_ command: SystemCommand) async throws
}

enum SystemCommandError: LocalizedError, Equatable {
    case failed(SystemCommand)

    var errorDescription: String? {
        switch self {
        case let .failed(command): "\(command.displayName) didn't work. macOS refused the request."
        }
    }
}

/// Each command uses a documented route where one exists: Lock Screen sends
/// ⌃⌘Q, Sleep Display runs `pmset displaysleepnow`, and Mission Control, Show
/// Desktop, and the screen saver open their system apps.
@MainActor
final class SystemCommandPerformer: SystemCommandPerforming {
    static let missionControl = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
    static let screenSaver = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")

    private let keystrokes: any KeystrokePosting
    private let opener: any ResourceOpening
    private let processes: any ProcessRunning
    private let microphone: any MicrophoneMuteControlling
    private let keepAwake: any KeepAwakeControlling

    init(
        keystrokes: any KeystrokePosting,
        opener: any ResourceOpening,
        processes: any ProcessRunning = SystemProcessRunner(),
        microphone: any MicrophoneMuteControlling,
        keepAwake: any KeepAwakeControlling
    ) {
        self.keystrokes = keystrokes
        self.opener = opener
        self.processes = processes
        self.microphone = microphone
        self.keepAwake = keepAwake
    }

    func perform(_ command: SystemCommand) async throws {
        switch command {
        case .lockScreen:
            guard keystrokes.post(KeyStroke(keyCode: 12, modifiers: [.control, .command])) else {
                throw SystemCommandError.failed(command)
            }
        case .sleepDisplay:
            try await runTool("/usr/bin/pmset", ["displaysleepnow"], command: command)
        case .missionControl:
            try await opener.open(Self.missionControl)
        case .showDesktop:
            // Mission Control's executable shows the desktop when passed "1".
            try await runTool(
                Self.missionControl.appending(path: "Contents/MacOS/Mission Control").path,
                ["1"],
                command: command
            )
        case .startScreenSaver:
            try await opener.open(Self.screenSaver)
        case .toggleMicrophoneMute:
            _ = try microphone.toggleMute()
        case .toggleKeepAwake:
            _ = try keepAwake.toggle()
        }
    }

    private func runTool(_ path: String, _ arguments: [String], command: SystemCommand) async throws {
        let result = try await processes.run(
            URL(fileURLWithPath: path),
            arguments: arguments,
            timeout: .seconds(5),
            capturesOutput: false
        )
        guard result.status == 0, !result.timedOut else { throw SystemCommandError.failed(command) }
    }
}

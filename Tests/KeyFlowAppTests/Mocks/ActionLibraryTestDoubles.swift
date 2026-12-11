import Foundation
import KeyFlowCore

@testable import KeyFlowApp

@MainActor
final class RecordingKeystrokePoster: KeystrokePosting {
    var posted: [KeyStroke] = []
    var succeeds = true

    func post(_ keyStroke: KeyStroke) -> Bool {
        posted.append(keyStroke)
        return succeeds
    }
}

@MainActor
final class RecordingResourceOpener: ResourceOpening {
    var opened: [URL] = []
    var existingPaths: Set<String> = []
    /// While set, `open` waits until it is resumed, to test repeated triggers.
    var gate: CheckedContinuation<Void, Never>?
    var holdsOpen = false

    func open(_ url: URL) async throws {
        opened.append(url)
        if holdsOpen {
            await withCheckedContinuation { gate = $0 }
        }
    }

    func release() {
        gate?.resume()
        gate = nil
    }

    func fileExists(at path: String) -> Bool { existingPaths.contains(path) }
}

final class RecordingShortcutsRunner: ShortcutsRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var runs: [String] = []
    var names = ["Morning Routine", "Focus"]
    var failure: ShortcutsRunnerError?

    var ranNames: [String] { lock.withLock { runs } }

    func run(named name: String) async throws {
        lock.withLock { runs.append(name) }
        if let failure { throw failure }
    }

    func shortcutNames() async throws -> [String] { names }
}

@MainActor
final class RecordingSystemCommands: SystemCommandPerforming {
    var performed: [SystemCommand] = []

    func perform(_ command: SystemCommand) async throws {
        performed.append(command)
    }
}

@MainActor
final class RecordingMediaKeys: MediaKeyControlling {
    var commands: [MediaCommand] = []
    var playPauseCount = 0

    func pressPlayPause() -> Bool {
        playPauseCount += 1
        return true
    }

    func press(_ command: MediaCommand) -> Bool {
        commands.append(command)
        return true
    }
}

@MainActor
final class RecordingMicrophone: MicrophoneMuteControlling {
    var isMuted = false
    var failure: MicrophoneMuteError?

    func toggleMute() throws -> Bool {
        if let failure { throw failure }
        isMuted.toggle()
        return isMuted
    }
}

@MainActor
final class RecordingKeepAwake: KeepAwakeControlling {
    var isKeepingAwake = false

    func toggle() throws -> Bool {
        isKeepingAwake.toggle()
        return isKeepingAwake
    }
}

/// A process runner that records calls and returns scripted results.
final class ScriptedProcessRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(String, [String])] = []
    var result = ProcessResult(status: 0, output: Data(), timedOut: false)

    var invocations: [(String, [String])] { lock.withLock { calls } }

    func run(_ executable: URL, arguments: [String], timeout _: Duration, capturesOutput _: Bool) async throws
        -> ProcessResult
    {
        lock.withLock { calls.append((executable.path, arguments)) }
        return result
    }
}

@MainActor
final class RecordingTextInserter: TextInserting {
    var inserted: [String] = []
    var failure: InsertTextError?

    func insert(_ text: String) async throws {
        if let failure { throw failure }
        inserted.append(text)
    }
}

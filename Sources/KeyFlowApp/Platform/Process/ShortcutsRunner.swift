import Foundation

/// Runs and lists shortcuts from the Shortcuts app through `/usr/bin/shortcuts`.
/// Output of a run is discarded; only success or failure is reported.
protocol ShortcutsRunning: Sendable {
    func run(named name: String) async throws
    func shortcutNames() async throws -> [String]
}

enum ShortcutsRunnerError: LocalizedError, Equatable {
    case failed(Int32)
    case timedOut

    var errorDescription: String? {
        switch self {
        case let .failed(status):
            "The shortcut failed or could not be found (status \(status)). Check its name in the Shortcuts app."
        case .timedOut: "The shortcut took longer than a minute and was stopped."
        }
    }
}

struct SystemShortcutsRunner: ShortcutsRunning {
    static let executable = URL(fileURLWithPath: "/usr/bin/shortcuts")
    static let runTimeout: Duration = .seconds(65)
    static let listTimeout: Duration = .seconds(10)

    var processes: any ProcessRunning = SystemProcessRunner()

    func run(named name: String) async throws {
        let result = try await processes.run(
            Self.executable,
            arguments: ["run", name],
            timeout: Self.runTimeout,
            capturesOutput: false
        )
        if result.timedOut { throw ShortcutsRunnerError.timedOut }
        guard result.status == 0 else { throw ShortcutsRunnerError.failed(result.status) }
    }

    func shortcutNames() async throws -> [String] {
        let result = try await processes.run(
            Self.executable,
            arguments: ["list"],
            timeout: Self.listTimeout,
            capturesOutput: true
        )
        guard result.status == 0, !result.timedOut else { throw ShortcutsRunnerError.failed(result.status) }
        return Self.parseNames(result.output)
    }

    /// One shortcut name per line; blank lines are ignored and duplicates kept once.
    static func parseNames(_ output: Data) -> [String] {
        var seen = Set<String>()
        return String(decoding: output, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

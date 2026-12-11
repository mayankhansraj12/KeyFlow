import Foundation
import KeyFlowCore

/// Runs named sequences step by step. At most four run at once, each for at
/// most a minute; pausing KeyFlow stops them all.
@MainActor
final class SequenceRunner {
    static let maximumConcurrentRuns = 4
    static let runTimeLimit: Duration = .seconds(60)

    enum RunError: LocalizedError, Equatable {
        case missingSequence
        case tooManyRunning
        case stopped(step: Int, of: Int, String)

        var errorDescription: String? {
            switch self {
            case .missingSequence: "The sequence no longer exists. Choose another."
            case .tooManyRunning: "Four sequences are already running."
            case let .stopped(step, total, reason): "Stopped at step \(step) of \(total): \(reason)"
            }
        }
    }

    private var running: [UUID: Task<Void, Error>] = [:]
    private let sleep: @Sendable (Duration) async throws -> Void

    init(sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.sleep = sleep
    }

    var runningCount: Int { running.count }

    func isRunning(_ id: UUID) -> Bool { running[id] != nil }

    /// Runs `sequence`, executing each step with `perform`.
    func run(
        _ sequence: ActionSequence,
        perform: @escaping @MainActor (ActionDefinition) async throws -> Void
    ) async throws {
        if let existing = running[sequence.id] {
            switch sequence.concurrency {
            case .ignoreWhileRunning: return
            case .restart: existing.cancel()
            }
        }
        guard running.count < Self.maximumConcurrentRuns || running[sequence.id] != nil else {
            throw RunError.tooManyRunning
        }
        let sleep = sleep
        let task = Task { @MainActor in
            let deadline = ContinuousClock.now + Self.runTimeLimit
            for (index, step) in sequence.steps.enumerated() {
                try Task.checkCancellation()
                if step.delayBeforeMilliseconds > 0 {
                    try await sleep(.milliseconds(step.delayBeforeMilliseconds))
                }
                guard ContinuousClock.now < deadline else {
                    throw RunError.stopped(
                        step: index + 1, of: sequence.steps.count, "the one-minute limit was reached")
                }
                do {
                    try await perform(step.action)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw RunError.stopped(step: index + 1, of: sequence.steps.count, error.localizedDescription)
                }
            }
        }
        running[sequence.id] = task
        defer { if running[sequence.id] == task { running[sequence.id] = nil } }
        do {
            try await task.value
        } catch is CancellationError {
            return
        }
    }

    func cancelAll() {
        for task in running.values { task.cancel() }
        running.removeAll()
    }
}

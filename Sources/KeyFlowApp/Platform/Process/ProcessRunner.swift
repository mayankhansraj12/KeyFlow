import Foundation

/// The outcome of a finished child process.
struct ProcessResult: Equatable, Sendable {
    let status: Int32
    let output: Data
    let timedOut: Bool
}

/// Runs a child process off the main actor with a timeout. Standard input and
/// error go to the null device; standard output is kept only when asked for,
/// up to `outputLimit` bytes. Cancelling the calling task terminates the child.
protocol ProcessRunning: Sendable {
    func run(
        _ executable: URL,
        arguments: [String],
        timeout: Duration,
        capturesOutput: Bool
    ) async throws -> ProcessResult
}

struct SystemProcessRunner: ProcessRunning {
    static let outputLimit = 1 << 20

    func run(
        _ executable: URL,
        arguments: [String],
        timeout: Duration,
        capturesOutput: Bool
    ) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let collector = OutputCollector(limit: Self.outputLimit)
        if capturesOutput {
            let pipe = Pipe()
            process.standardOutput = pipe
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    collector.append(data)
                }
            }
        } else {
            process.standardOutput = FileHandle.nullDevice
        }
        let state = TimeoutState()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessResult, Error>) in
                process.terminationHandler = { finished in
                    if capturesOutput, let pipe = finished.standardOutput as? Pipe {
                        pipe.fileHandleForReading.readabilityHandler = nil
                        collector.append(pipe.fileHandleForReading.availableData)
                    }
                    continuation.resume(
                        returning: ProcessResult(
                            status: finished.terminationStatus,
                            output: collector.data,
                            timedOut: state.didTimeOut
                        )
                    )
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                    return
                }
                Task.detached {
                    try? await Task.sleep(for: timeout)
                    guard process.isRunning else { return }
                    state.markTimedOut()
                    process.terminate()
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var buffer = Data()

    init(limit: Int) { self.limit = limit }

    func append(_ data: Data) {
        lock.withLock {
            let room = limit - buffer.count
            guard room > 0 else { return }
            buffer.append(data.prefix(room))
        }
    }

    var data: Data { lock.withLock { buffer } }
}

private final class TimeoutState: @unchecked Sendable {
    private let lock = NSLock()
    private var timedOut = false

    func markTimedOut() { lock.withLock { timedOut = true } }
    var didTimeOut: Bool { lock.withLock { timedOut } }
}

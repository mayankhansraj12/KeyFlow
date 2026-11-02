import Darwin
import Foundation
import KeyFlowCore

/// Keeps one KeyFlow process running per user account, so two copies (for
/// example a development build beside the installed app) never run two
/// keyboard taps and multitouch providers at once.
///
/// The lock is an advisory `flock(2)` on a file beside the configuration. It is
/// held for the life of the process and released by the kernel when the
/// process exits, even after a crash. The holder writes its process identifier
/// into the file so a second copy can bring the running one forward.
@MainActor
final class SingleInstanceLock {
    enum Outcome: Equatable {
        case acquired
        /// Another process holds the lock; its identifier, if it recorded one.
        case heldByAnotherProcess(processIdentifier: pid_t?)
        /// The lock file could not be opened or locked (`errno`). KeyFlow then
        /// runs unguarded rather than refusing to start.
        case unavailable(errno: Int32)
    }

    let url: URL
    private let descriptor = LockDescriptor()

    init(url: URL) {
        self.url = url
    }

    /// `~/Library/Application Support/KeyFlow/.instance.lock`.
    static func defaultURL(fileManager: FileManager = .default) -> URL {
        ConfigurationRepository.defaultFileURL(fileManager: fileManager)
            .deletingLastPathComponent()
            .appendingPathComponent(".instance.lock")
    }

    var isHeld: Bool { descriptor.value >= 0 }

    /// Takes the lock, retrying while another process holds it for up to
    /// `gracePeriod`. The wait lets a relaunched copy start while the previous
    /// process is still finishing its exit.
    func acquire(gracePeriod: Duration, retryInterval: Duration = .milliseconds(100)) async -> Outcome {
        let clock = ContinuousClock()
        let deadline = clock.now + gracePeriod
        while true {
            let outcome = tryAcquire()
            guard case .heldByAnotherProcess = outcome, clock.now < deadline else { return outcome }
            do {
                try await Task.sleep(for: min(retryInterval, clock.now.duration(to: deadline)))
            } catch {
                return outcome
            }
        }
    }

    /// One non-blocking attempt.
    func tryAcquire() -> Outcome {
        guard descriptor.value < 0 else { return .acquired }
        let directory = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            return .unavailable(errno: EIO)
        }
        let candidate = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard candidate >= 0 else { return .unavailable(errno: errno) }
        guard flock(candidate, LOCK_EX | LOCK_NB) == 0 else {
            let failure = errno
            defer { close(candidate) }
            guard failure == EWOULDBLOCK || failure == EINTR else { return .unavailable(errno: failure) }
            return .heldByAnotherProcess(processIdentifier: Self.recordedOwner(of: candidate))
        }
        descriptor.value = candidate
        Self.recordOwner(getpid(), in: candidate)
        return .acquired
    }

    /// Releases the lock early. Only tests need this; a running KeyFlow keeps
    /// the lock until it exits.
    func release() {
        descriptor.close()
    }

    private static func recordOwner(_ processIdentifier: pid_t, in descriptor: Int32) {
        let record = Array("\(processIdentifier)\n".utf8)
        guard ftruncate(descriptor, 0) == 0 else { return }
        _ = record.withUnsafeBytes { pwrite(descriptor, $0.baseAddress, $0.count, 0) }
    }

    private static func recordedOwner(of descriptor: Int32) -> pid_t? {
        var buffer = [UInt8](repeating: 0, count: 32)
        let count = buffer.withUnsafeMutableBytes { pread(descriptor, $0.baseAddress, $0.count, 0) }
        guard count > 0 else { return nil }
        let text = String(decoding: buffer.prefix(count), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = pid_t(text), value > 0 else { return nil }
        return value
    }
}

/// Owns the locked descriptor; closing it releases the `flock`.
private final class LockDescriptor {
    var value: Int32 = -1

    func close() {
        guard value >= 0 else { return }
        flock(value, LOCK_UN)
        Darwin.close(value)
        value = -1
    }

    deinit {
        close()
    }
}

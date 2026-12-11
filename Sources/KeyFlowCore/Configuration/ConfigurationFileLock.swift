import Foundation

/// An advisory `flock(2)` lock shared by every KeyFlow process that writes the
/// same configuration file, so two instances (a relaunch overlap or a
/// development build beside the installed app) never interleave writes.
enum ConfigurationFileLock {
    static func withExclusiveLock<T>(
        at url: URL,
        timeout: TimeInterval,
        _ body: () throws -> T
    ) throws -> T {
        let descriptor = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(descriptor) }

        let deadline = Date().addingTimeInterval(max(timeout, 0))
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            let failure = errno
            guard failure == EWOULDBLOCK || failure == EINTR else {
                throw POSIXError(POSIXErrorCode(rawValue: failure) ?? .EIO)
            }
            guard Date() < deadline else { throw ConfigurationStoreError.storageBusy }
            usleep(10_000)
        }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }
}

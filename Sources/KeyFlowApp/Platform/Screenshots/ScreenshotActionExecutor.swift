import Foundation
import KeyFlowCore

/// How long a screenshot request waits for macOS to write its file.
struct ScreenshotWaitTiming: Sendable {
    /// A full-screen capture is written almost immediately.
    var fullScreen: Duration = .seconds(6)
    /// A selection waits for the user to drag out an area or press Esc.
    var selection: Duration = .seconds(90)
    /// Added while the floating thumbnail holds the file back (about five seconds).
    var floatingThumbnail: Duration = .seconds(10)
    /// After that, a thumbnail the user is still editing or dragging is "pending":
    /// the copy keeps waiting in the background instead of failing the action.
    var pendingCopy: Duration = .seconds(300)
    /// Further displays' files follow the first one closely.
    var additionalDisplays: Duration = .seconds(1)
    /// A full-screen capture happens as soon as the shortcut is posted, so a
    /// pending copy accepts only a file whose name records a capture time from
    /// just before the request until this long after it. A selection may be
    /// captured until the copy became pending.
    var fullScreenCaptureWindow: Duration = .seconds(3)

    static let standard = ScreenshotWaitTiming()

    func initialWait(interactive: Bool, floatingThumbnail showsThumbnail: Bool) -> Duration {
        (interactive ? selection : fullScreen) + (showsThumbnail ? floatingThumbnail : .zero)
    }
}

@MainActor
final class ScreenshotActionExecutor {
    private let system: any ScreenshotSystemAccessing
    private let timing: ScreenshotWaitTiming
    private let directoryChangeMonitor: DirectoryChangeMonitor
    private var pendingCopies: [UUID: Task<Void, Never>] = [:]

    private static let fileNameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter
    }()

    init(
        system: any ScreenshotSystemAccessing,
        timing: ScreenshotWaitTiming = .standard,
        directoryChangeMonitor: DirectoryChangeMonitor = DirectoryChangeMonitor()
    ) {
        self.system = system
        self.timing = timing
        self.directoryChangeMonitor = directoryChangeMonitor
    }

    /// The number of copies still waiting for macOS to release a thumbnail.
    var pendingCopyCount: Int { pendingCopies.count }

    func capture(interactive: Bool, storage: ScreenshotStorageSettings) async throws {
        let configuration = system.configuration()
        let plan = try ScreenshotCopyPlan.make(
            storage: storage,
            system: configuration,
            screenRecordingGranted: { system.screenRecordingGranted() }
        )
        switch plan {
        case .systemShortcut:
            try postSystemShortcut(interactive: interactive)
        case .systemShortcutWithoutCopy:
            try postSystemShortcut(interactive: interactive)
            throw ActionExecutionError.screenshotCopyRequiresScreenRecording
        case let .copySystemFile(folder):
            try await copySystemScreenshot(interactive: interactive, configuration: configuration, into: folder)
        case let .captureWithTool(folder):
            try await captureWithTool(interactive: interactive, target: configuration.target, into: folder)
        }
    }

    private func postSystemShortcut(interactive: Bool) throws {
        guard case let .available(combination) = system.shortcut(interactive: interactive) else {
            throw ActionExecutionError.screenshotShortcutDisabled
        }
        try system.post(combination)
    }

    private func copySystemScreenshot(
        interactive: Bool,
        configuration: SystemScreenshotConfiguration,
        into folder: URL
    ) async throws {
        let directory = configuration.fileDirectory
        guard let existingNames = try? ScreenshotFileMatcher.existingNames(in: directory) else {
            throw ActionExecutionError.screenshotOutputUnavailable
        }
        let matcher = ScreenshotFileMatcher(
            existingNames: existingNames,
            startedAt: Date(),
            namePrefix: configuration.fileNamePrefix
        )
        try postSystemShortcut(interactive: interactive)
        let expectedCount = interactive ? 1 : system.displayCount()
        do {
            let files = try await waitForScreenshots(
                in: directory,
                matcher: matcher,
                expectedCount: expectedCount,
                timeout: timing.initialWait(
                    interactive: interactive,
                    floatingThumbnail: configuration.showsFloatingThumbnail
                )
            )
            try await Self.copyInBackground(files, to: folder)
        } catch ActionExecutionError.screenshotOutputUnavailable where configuration.showsFloatingThumbnail {
            // macOS writes the file only once its floating thumbnail is dismissed, and
            // never when the thumbnail is dragged elsewhere. Neither means the capture failed.
            KeyFlowLog.actions.info("Screenshot file is still held by the floating thumbnail; copy pending")
            let captureInterval = pendingCaptureInterval(startedAt: matcher.startedAt, interactive: interactive)
            schedulePendingCopy(
                in: directory,
                matcher: matcher.capturedWithin(captureInterval),
                expectedCount: expectedCount,
                into: folder
            )
        }
    }

    /// When the requested capture can have happened. Names record whole
    /// seconds, so the interval starts a little before the request.
    private func pendingCaptureInterval(startedAt: Date, interactive: Bool) -> DateInterval {
        let start = startedAt.addingTimeInterval(-2)
        let window = timing.fullScreenCaptureWindow.components
        let fullScreenEnd = startedAt.addingTimeInterval(
            TimeInterval(window.seconds) + TimeInterval(window.attoseconds) / 1_000_000_000_000_000_000
        )
        return DateInterval(start: start, end: max(interactive ? Date() : fullScreenEnd, start))
    }

    private func schedulePendingCopy(
        in directory: URL,
        matcher: ScreenshotFileMatcher,
        expectedCount: Int,
        into folder: URL
    ) {
        let identifier = UUID()
        pendingCopies[identifier] = Task { [weak self] in
            defer { self?.pendingCopies[identifier] = nil }
            guard let self else { return }
            do {
                let files = try await waitForScreenshots(
                    in: directory,
                    matcher: matcher,
                    expectedCount: expectedCount,
                    timeout: timing.pendingCopy
                )
                // The first matching capture ends the wait; nothing later is taken.
                try await Self.copyInBackground(Array(files.prefix(expectedCount)), to: folder)
                KeyFlowLog.actions.info("Pending screenshot copy saved")
            } catch {
                KeyFlowLog.actions.error(
                    "Pending screenshot copy was not saved: \(error.localizedDescription, privacy: .private)"
                )
            }
        }
    }

    private func captureWithTool(
        interactive: Bool,
        target: SystemScreenshotTarget,
        into folder: URL
    ) async throws {
        let baseName = "Screenshot \(Self.fileNameFormatter.string(from: .now))"
        // screencapture writes one file per display when it is given one name per display.
        let outputCount = interactive ? 1 : system.displayCount()
        let outputs = (0..<outputCount).map { index in
            ScreenshotFileCopier.uniqueDestination(
                for: folder.appendingPathComponent(index == 0 ? "\(baseName).png" : "\(baseName) (\(index + 1)).png")
            )
        }
        var arguments = ["-t", "png"]
        if interactive { arguments.append("-i") }
        arguments.append(contentsOf: outputs.map(\.path))

        let status = try await system.runScreenCapture(arguments: arguments)
        let captured = outputs.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !captured.isEmpty else {
            // Esc during a selection makes screencapture exit without a file.
            throw interactive || status == 0
                ? ActionExecutionError.screenshotOutputUnavailable : ActionExecutionError.screenshotFailed(status)
        }
        try await system.deliver(captured, to: target)
    }

    private func waitForScreenshots(
        in directory: URL,
        matcher: ScreenshotFileMatcher,
        expectedCount: Int,
        timeout: Duration
    ) async throws -> [URL] {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        var siblingDeadline: ContinuousClock.Instant?
        while true {
            let modificationDate = Self.modificationDate(of: directory)
            let files = try matcher.newScreenshots(in: directory)
            if files.count >= expectedCount { return files }
            if !files.isEmpty {
                let limit = siblingDeadline ?? clock.now + timing.additionalDisplays
                siblingDeadline = limit
                if clock.now >= limit { return files }
            }
            let limit = min(deadline, siblingDeadline ?? deadline)
            guard clock.now < limit else {
                if !files.isEmpty { return files }
                throw ActionExecutionError.screenshotOutputUnavailable
            }
            // A file written between the listing and the monitor starting would
            // otherwise wait for the next event; re-list instead.
            if Self.modificationDate(of: directory) != modificationDate {
                try await Task.sleep(for: .milliseconds(50))
                continue
            }
            do {
                try await directoryChangeMonitor.waitForChange(in: directory, timeout: clock.now.duration(to: limit))
                // The change can arrive while screencapture is still finalizing files.
                try await Task.sleep(for: .milliseconds(120))
            } catch is CancellationError {
                throw CancellationError()
            } catch DirectoryChangeMonitorError.timedOut {
                continue
            } catch {
                // An unobservable folder fails explicitly instead of polling.
                throw ActionExecutionError.screenshotOutputUnavailable
            }
        }
    }

    private nonisolated static func modificationDate(of directory: URL) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: directory.path)[.modificationDate] as? Date
    }

    private nonisolated static func copyInBackground(_ files: [URL], to folder: URL) async throws {
        try await Task.detached(priority: .utility) {
            _ = try ScreenshotFileCopier.copy(files, to: folder)
        }.value
    }
}

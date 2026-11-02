import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Pending screenshot copies match their own capture", .serialized)
struct ScreenshotPendingCopyMatchingTests {
    private let fastTiming = ScreenshotWaitTiming(
        fullScreen: .milliseconds(150),
        selection: .milliseconds(150),
        floatingThumbnail: .milliseconds(100),
        pendingCopy: .seconds(4),
        additionalDisplays: .milliseconds(300)
    )

    /// The name macOS gives a screenshot captured at `date` (US English, 24-hour clock).
    private func screenshotName(capturedAt date: Date, suffix: String = "") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screenshot \(formatter.string(from: date))\(suffix).png"
    }

    private func utcDate(_ text: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: text))
    }

    @Test("NF-8: capture times are read from macOS screenshot names in any language and clock style")
    func captureTimesAreParsed() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let morning = try utcDate("2026-11-03T10:15:30Z")
        let afternoon = try utcDate("2026-11-03T13:15:30Z")

        // A localized day-period marker cannot be read, so morning hours also yield the afternoon reading.
        #expect(
            ScreenshotCaptureTime.candidates(in: "Screenshot 2026-11-03 at 10.15.30.png", timeZone: utc) == [
                morning, morning.addingTimeInterval(12 * 3600),
            ])
        #expect(
            ScreenshotCaptureTime.candidates(in: "Screenshot 2026-11-03 at 1.15.30 PM (2).png", timeZone: utc)
                .contains(afternoon))
        #expect(
            ScreenshotCaptureTime.candidates(in: "Bildschirmfoto 2026-11-03 um 13.15.30.png", timeZone: utc) == [
                afternoon
            ])
        #expect(ScreenshotCaptureTime.candidates(in: "Screenshot.png", timeZone: utc).isEmpty)
        #expect(ScreenshotCaptureTime.candidates(in: "Screenshot 1.png", timeZone: utc).isEmpty)
    }

    @Test("NF-8: a restricted matcher accepts only captures inside the request's interval")
    func matcherChecksCaptureInterval() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let requestedAt = try utcDate("2026-11-03T10:15:30Z")
        var matcher = ScreenshotFileMatcher(
            existingNames: [],
            startedAt: requestedAt,
            namePrefix: "Screenshot"
        ).capturedWithin(DateInterval(start: requestedAt.addingTimeInterval(-2), duration: 5))
        matcher.timeZone = utc
        let writtenLater = requestedAt.addingTimeInterval(240)

        #expect(
            matcher.matches(
                fileName: "Screenshot 2026-11-03 at 10.15.30.png", creationDate: writtenLater,
                isMarkedScreenCapture: false))
        #expect(
            !matcher.matches(
                fileName: "Screenshot 2026-11-03 at 10.16.30.png", creationDate: writtenLater,
                isMarkedScreenCapture: false))
        // Without a timestamp in the name, the creation date must fall in the interval.
        #expect(
            matcher.matches(
                fileName: "Screenshot.png", creationDate: requestedAt.addingTimeInterval(1),
                isMarkedScreenCapture: false))
        #expect(!matcher.matches(fileName: "Screenshot.png", creationDate: writtenLater, isMarkedScreenCapture: false))
    }

    @Test("NF-8: a pending copy ignores a later manual screenshot, copies the requested one, then stops")
    func pendingCopyTakesOnlyItsOwnCapture() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        let copies = try ActionAreaTemporaryFolder("Copies")
        defer {
            desktop.remove()
            copies.remove()
        }
        let system = ActionAreaScreenshotSystem(
            configuration: SystemScreenshotSettings.configuration(
                location: desktop.url.path, showsFloatingThumbnail: true)
        )
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)
        let requestedAt = Date()
        let storage = ScreenshotStorageSettings(
            saveAdditionalCopy: true,
            mode: .customFolder,
            customFolderPath: copies.url.path
        )

        try await executor.capture(interactive: false, storage: storage)
        #expect(executor.pendingCopyCount == 1)

        let manual = screenshotName(capturedAt: requestedAt.addingTimeInterval(90))
        desktop.write(manual)
        try await Task.sleep(for: .milliseconds(400))
        #expect(copies.names().isEmpty)
        #expect(executor.pendingCopyCount == 1)

        let requested = screenshotName(capturedAt: requestedAt)
        desktop.write(requested)
        #expect(await actionAreaWaitUntil { copies.names() == [requested] })
        #expect(await actionAreaWaitUntil { executor.pendingCopyCount == 0 })

        desktop.write(screenshotName(capturedAt: requestedAt, suffix: " (2)"))
        try await Task.sleep(for: .milliseconds(300))
        #expect(copies.names() == [requested])
    }

    @Test("NF-8: a selection's pending copy accepts a capture made before it became pending")
    func selectionPendingCopyAcceptsItsCapture() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        let copies = try ActionAreaTemporaryFolder("Copies")
        defer {
            desktop.remove()
            copies.remove()
        }
        let system = ActionAreaScreenshotSystem(
            configuration: SystemScreenshotSettings.configuration(
                location: desktop.url.path, showsFloatingThumbnail: true)
        )
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)
        let requestedAt = Date()
        let storage = ScreenshotStorageSettings(
            saveAdditionalCopy: true,
            mode: .customFolder,
            customFolderPath: copies.url.path
        )

        try await executor.capture(interactive: true, storage: storage)
        #expect(executor.pendingCopyCount == 1)

        let requested = screenshotName(capturedAt: requestedAt)
        desktop.write(requested)

        #expect(await actionAreaWaitUntil { copies.names() == [requested] })
        #expect(await actionAreaWaitUntil { executor.pendingCopyCount == 0 })
    }
}

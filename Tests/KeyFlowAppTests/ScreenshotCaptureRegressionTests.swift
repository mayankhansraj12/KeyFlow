import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Screenshot capture regressions", .serialized)
struct ScreenshotCaptureRegressionTests {
    private let fastTiming = ScreenshotWaitTiming(
        fullScreen: .milliseconds(150),
        selection: .milliseconds(150),
        floatingThumbnail: .milliseconds(100),
        pendingCopy: .seconds(3),
        additionalDisplays: .milliseconds(300)
    )

    private func configuration(
        target: String? = nil,
        folder: ActionAreaTemporaryFolder,
        thumbnail: Bool = false
    ) -> SystemScreenshotConfiguration {
        SystemScreenshotSettings.configuration(
            target: target,
            location: folder.url.path,
            showsFloatingThumbnail: thumbnail
        )
    }

    private func copyStorage(_ mode: ScreenshotStorageMode, folder: ActionAreaTemporaryFolder? = nil)
        -> ScreenshotStorageSettings
    {
        ScreenshotStorageSettings(saveAdditionalCopy: true, mode: mode, customFolderPath: folder?.url.path)
    }

    @Test("KB-4: the default folder never receives a second copy of a macOS screenshot file")
    func defaultFolderIsNotDuplicated() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        defer { desktop.remove() }
        let system = ActionAreaScreenshotSystem(configuration: configuration(folder: desktop))
        system.onPost = { desktop.write("Screenshot 2026-11-03 at 10.00.00.png") }
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)

        try await executor.capture(interactive: false, storage: copyStorage(.systemDefault))
        try await executor.capture(interactive: false, storage: copyStorage(.customFolder, folder: desktop))

        #expect(
            system.posted == [SystemScreenshotShortcuts.defaultFullScreen, SystemScreenshotShortcuts.defaultFullScreen])
        #expect(desktop.names() == ["Screenshot 2026-11-03 at 10.00.00.png"])
        #expect(
            ScreenshotCopyStatus.describe(
                storage: copyStorage(.systemDefault),
                system: system.configurationValue,
                screenRecordingGranted: false
            ).hasPrefix("No copy needed")
        )
    }

    @Test("KB-4: a custom folder receives exactly one copy under the macOS file name")
    func customFolderReceivesOneCopy() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        let copies = try ActionAreaTemporaryFolder("Copies")
        defer {
            desktop.remove()
            copies.remove()
        }
        copies.write("Screenshot A.png")
        let system = ActionAreaScreenshotSystem(configuration: configuration(folder: desktop))
        system.onPost = { desktop.write("Screenshot A.png") }
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)

        try await executor.capture(interactive: false, storage: copyStorage(.customFolder, folder: copies))

        #expect(desktop.names() == ["Screenshot A.png"])
        #expect(copies.names() == ["Screenshot A 2.png", "Screenshot A.png"])
    }

    @Test("KB-5: non-file destinations never run screencapture without Screen Recording")
    func toolCaptureRequiresScreenRecording() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        defer { desktop.remove() }
        let system = ActionAreaScreenshotSystem(configuration: configuration(target: "clipboard", folder: desktop))
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)

        await #expect(throws: ActionExecutionError.screenshotCopyRequiresScreenRecording) {
            try await executor.capture(interactive: false, storage: copyStorage(.systemDefault))
        }

        #expect(system.posted == [SystemScreenshotShortcuts.defaultFullScreen])
        #expect(system.screenCaptureArguments.isEmpty)
        #expect(system.deliveries.isEmpty)
        #expect(
            ScreenshotCopyStatus.describe(
                storage: copyStorage(.systemDefault),
                system: system.configurationValue,
                screenRecordingGranted: false
            ).contains("Needs Screen Recording")
        )
    }

    @Test("KB-5: with Screen Recording, screencapture writes one file per display and delivers them")
    func toolCaptureCoversEveryDisplay() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        defer { desktop.remove() }
        let system = ActionAreaScreenshotSystem(configuration: configuration(target: "preview", folder: desktop))
        system.screenRecording = true
        system.displays = 3
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)

        try await executor.capture(interactive: false, storage: copyStorage(.systemDefault))
        try await executor.capture(interactive: true, storage: copyStorage(.systemDefault))

        #expect(system.posted.isEmpty)
        let fullScreenOutputs = system.screenCaptureArguments.first?.filter { $0.hasPrefix("/") } ?? []
        #expect(fullScreenOutputs.count == 3)
        #expect(fullScreenOutputs.allSatisfy { $0.hasPrefix(desktop.url.path) })
        #expect(system.screenCaptureArguments.last?.contains("-i") == true)
        #expect(system.screenCaptureArguments.last?.filter { $0.hasPrefix("/") }.count == 1)
        #expect(system.deliveries.map(\.files.count) == [3, 1])
        #expect(system.deliveries.allSatisfy { $0.target == .preview })
    }

    @Test("KB-6: Preview and Mail receive files as opened documents, not launch arguments")
    func deliveryOpensDocuments() {
        #expect(
            ScreenshotDeliveryRoute.route(for: .preview)
                == .openDocuments(applicationBundleIdentifier: "com.apple.Preview")
        )
        #expect(
            ScreenshotDeliveryRoute.route(for: .mail) == .openDocuments(applicationBundleIdentifier: "com.apple.mail")
        )
        #expect(ScreenshotDeliveryRoute.route(for: .messages) == .composeMessage)
        #expect(ScreenshotDeliveryRoute.route(for: .clipboard) == .pasteboard)
    }

    @Test("KB-10: only new, system-named or system-tagged images created after the request match")
    func matcherRejectsUnrelatedImages() throws {
        let folder = try ActionAreaTemporaryFolder("Matcher")
        defer { folder.remove() }
        folder.write("Screenshot old.png")
        let matcher = ScreenshotFileMatcher(
            existingNames: try ScreenshotFileMatcher.existingNames(in: folder.url),
            startedAt: Date(),
            namePrefix: "Screenshot"
        )
        folder.write("Screenshot new.png")
        folder.write("holiday.jpg")
        folder.write("Screenshot notes.txt")
        let localized = folder.write("Bildschirmfoto 2026.png")
        let marked = Data([0x62, 0x70, 0x6C, 0x69, 0x73, 0x74])
        let status = localized.withUnsafeFileSystemRepresentation { path in
            marked.withUnsafeBytes {
                setxattr(path, ScreenshotFileMatcher.screenCaptureAttribute, $0.baseAddress, $0.count, 0, 0)
            }
        }

        #expect(status == 0)
        #expect(
            try matcher.newScreenshots(in: folder.url).map(\.lastPathComponent) == [
                "Bildschirmfoto 2026.png", "Screenshot new.png",
            ])
        #expect(
            !matcher.matches(
                fileName: "Screenshot late.png", creationDate: Date(timeIntervalSinceNow: -30),
                isMarkedScreenCapture: true))
        #expect(!matcher.matches(fileName: "Screenshot nodate.png", creationDate: nil, isMarkedScreenCapture: true))
    }

    @Test("KB-10: an unrelated image does not satisfy the wait, and a missing file fails without a thumbnail")
    func unrelatedImageIsNotCopied() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        let copies = try ActionAreaTemporaryFolder("Copies")
        defer {
            desktop.remove()
            copies.remove()
        }
        let system = ActionAreaScreenshotSystem(configuration: configuration(folder: desktop))
        system.onPost = { desktop.write("download.png") }
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)

        await #expect(throws: ActionExecutionError.screenshotOutputUnavailable) {
            try await executor.capture(interactive: false, storage: copyStorage(.customFolder, folder: copies))
        }
        #expect(copies.names().isEmpty)
        #expect(executor.pendingCopyCount == 0)
    }

    @Test("KB-10: a file held by the floating thumbnail is pending, then copied when macOS saves it")
    func thumbnailDelayIsPending() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        let copies = try ActionAreaTemporaryFolder("Copies")
        defer {
            desktop.remove()
            copies.remove()
        }
        let system = ActionAreaScreenshotSystem(configuration: configuration(folder: desktop, thumbnail: true))
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)

        try await executor.capture(interactive: false, storage: copyStorage(.customFolder, folder: copies))
        #expect(executor.pendingCopyCount == 1)

        desktop.write("Screenshot held.png")
        #expect(await actionAreaWaitUntil { copies.names() == ["Screenshot held.png"] })
        #expect(await actionAreaWaitUntil { executor.pendingCopyCount == 0 })
    }

    @Test("KB-10: all display files of one capture are copied")
    func multiDisplayFilesAreCopied() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        let copies = try ActionAreaTemporaryFolder("Copies")
        defer {
            desktop.remove()
            copies.remove()
        }
        let system = ActionAreaScreenshotSystem(configuration: configuration(folder: desktop))
        system.displays = 2
        system.onPost = {
            desktop.write("Screenshot B.png")
            desktop.write("Screenshot B (2).png")
        }
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)

        try await executor.capture(interactive: false, storage: copyStorage(.customFolder, folder: copies))

        #expect(copies.names() == ["Screenshot B (2).png", "Screenshot B.png"])
    }

    @Test("KB-10: a disabled macOS shortcut fails honestly and posts nothing")
    func disabledShortcutFails() async throws {
        let desktop = try ActionAreaTemporaryFolder("Desktop")
        defer { desktop.remove() }
        let system = ActionAreaScreenshotSystem(configuration: configuration(folder: desktop))
        system.shortcutValue = .disabled
        let executor = ScreenshotActionExecutor(system: system, timing: fastTiming)

        await #expect(throws: ActionExecutionError.screenshotShortcutDisabled) {
            try await executor.capture(interactive: false, storage: .default)
        }
        await #expect(throws: ActionExecutionError.screenshotShortcutDisabled) {
            try await executor.capture(interactive: true, storage: copyStorage(.customFolder, folder: desktop))
        }
        #expect(system.posted.isEmpty)
    }

    @Test("KB-10: symbolic hot-key preferences resolve to disabled, remapped or default shortcuts")
    func shortcutPreferencesAreParsed() {
        func entry(enabled: Bool, keyCode: Int, flags: Int) -> [String: Any] {
            ["enabled": enabled, "value": ["parameters": [65535, keyCode, flags], "type": "standard"]]
        }

        #expect(
            SystemScreenshotShortcuts.resolve(hotKeys: nil, interactive: false)
                == .available(SystemScreenshotShortcuts.defaultFullScreen))
        #expect(
            SystemScreenshotShortcuts.resolve(
                hotKeys: ["28": entry(enabled: false, keyCode: 20, flags: 1_179_648)], interactive: false) == .disabled)
        #expect(
            SystemScreenshotShortcuts.resolve(
                hotKeys: ["30": entry(enabled: true, keyCode: 65535, flags: 0)], interactive: true) == .disabled)
        #expect(
            SystemScreenshotShortcuts.resolve(
                hotKeys: ["30": entry(enabled: true, keyCode: 22, flags: 0x14_0000)], interactive: true)
                == .available(ScreenshotKeyCombination(keyCode: 22, modifierFlags: 0x14_0000))
        )
        #expect(
            SystemScreenshotShortcuts.resolve(
                hotKeys: ["28": entry(enabled: false, keyCode: 20, flags: 0)], interactive: true)
                == .available(SystemScreenshotShortcuts.defaultSelection)
        )
    }
}

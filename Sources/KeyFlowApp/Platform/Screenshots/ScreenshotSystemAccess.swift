import AppKit
import CoreGraphics
import Foundation

/// The system services a screenshot request touches, behind one seam so the
/// capture flow can be verified without posting events or running tools.
@MainActor
protocol ScreenshotSystemAccessing: AnyObject {
    func configuration() -> SystemScreenshotConfiguration
    func shortcut(interactive: Bool) -> SystemScreenshotShortcut
    func screenRecordingGranted() -> Bool
    func displayCount() -> Int
    func post(_ combination: ScreenshotKeyCombination) throws
    func runScreenCapture(arguments: [String]) async throws -> Int32
    func deliver(_ files: [URL], to target: SystemScreenshotTarget) async throws
}

/// How files captured for a macOS screenshot target reach that target.
enum ScreenshotDeliveryRoute: Equatable {
    case none
    case pasteboard
    /// Opened as documents, which also reaches an instance that is already running
    /// (launch arguments reach only a newly launched one).
    case openDocuments(applicationBundleIdentifier: String)
    /// The compose service reaches Messages whether or not it is already running.
    case composeMessage

    static func route(for target: SystemScreenshotTarget) -> Self {
        switch target {
        case .file: .none
        case .clipboard: .pasteboard
        case .preview: .openDocuments(applicationBundleIdentifier: "com.apple.Preview")
        case .mail: .openDocuments(applicationBundleIdentifier: "com.apple.mail")
        case .messages: .composeMessage
        }
    }
}

@MainActor
final class SystemScreenshotAccess: ScreenshotSystemAccessing {
    private let syntheticMarker: Int64
    private var pasteboardProviders: [ScreenshotPasteboardFileProvider] = []

    init(syntheticMarker: Int64) {
        self.syntheticMarker = syntheticMarker
    }

    func configuration() -> SystemScreenshotConfiguration { SystemScreenshotSettings.current() }

    func shortcut(interactive: Bool) -> SystemScreenshotShortcut {
        SystemScreenshotShortcuts.current(interactive: interactive)
    }

    func screenRecordingGranted() -> Bool { CGPreflightScreenCaptureAccess() }

    func displayCount() -> Int { max(1, NSScreen.screens.count) }

    func post(_ combination: ScreenshotKeyCombination) throws {
        guard
            let down = CGEvent(keyboardEventSource: nil, virtualKey: combination.keyCode, keyDown: true),
            let up = CGEvent(keyboardEventSource: nil, virtualKey: combination.keyCode, keyDown: false)
        else { throw ActionExecutionError.eventCreationFailed }
        let flags = CGEventFlags(rawValue: combination.modifierFlags)
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func runScreenCapture(arguments: [String]) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = arguments
            process.terminationHandler = { completed in
                continuation.resume(returning: completed.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func deliver(_ files: [URL], to target: SystemScreenshotTarget) async throws {
        switch ScreenshotDeliveryRoute.route(for: target) {
        case .none:
            return
        case .pasteboard:
            publishToPasteboard(files)
        case let .openDocuments(bundleIdentifier):
            try await open(files, withApplication: bundleIdentifier)
        case .composeMessage:
            guard let service = NSSharingService(named: .composeMessage) else {
                throw ActionExecutionError.applicationNotFound
            }
            service.perform(withItems: files)
        }
    }

    private func open(_ files: [URL], withApplication bundleIdentifier: String) async throws {
        guard let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            throw ActionExecutionError.applicationNotFound
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.open(files, withApplicationAt: applicationURL, configuration: configuration)
    }

    /// Advertises the encoded files lazily, so the clipboard does not hold a
    /// decoded full-resolution copy of every display.
    private func publishToPasteboard(_ urls: [URL]) {
        let providers = urls.map(ScreenshotPasteboardFileProvider.init(fileURL:))
        let items = providers.map { provider in
            let item = NSPasteboardItem()
            item.setDataProvider(provider, forTypes: [.png])
            return item
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        // AppKit calls the providers later, when another application requests the
        // clipboard bytes. Retain only the current clipboard generation.
        pasteboardProviders = providers
    }
}

private final class ScreenshotPasteboardFileProvider: NSObject, NSPasteboardItemDataProvider {
    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func pasteboard(
        _ pasteboard: NSPasteboard?,
        item: NSPasteboardItem,
        provideDataForType type: NSPasteboard.PasteboardType
    ) {
        guard type == .png, let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else { return }
        item.setData(data, forType: .png)
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {}
}

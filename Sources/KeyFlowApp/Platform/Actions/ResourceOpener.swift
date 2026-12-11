import AppKit
import Foundation

/// Hands a link, file, or folder to macOS to open with its default app.
@MainActor
protocol ResourceOpening: AnyObject {
    func open(_ url: URL) async throws
    func fileExists(at path: String) -> Bool
}

@MainActor
final class SystemResourceOpener: ResourceOpening {
    func open(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.open(url, configuration: configuration)
    }

    func fileExists(at path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }
}

import Darwin
import Foundation

/// Recognises the files macOS writes for one screenshot request.
///
/// A file matches only if it was absent before the shortcut was posted, has an
/// image extension, was created no earlier than just before the request, and is
/// either tagged by macOS as a screen capture or carries the system's screenshot
/// name prefix. Unrelated images saved to the same folder are therefore ignored.
///
/// With a `captureInterval`, a file must also have been captured within it:
/// the capture time macOS writes into the file name decides, or the creation
/// date when the name carries none. A copy that waits minutes for the floating
/// thumbnail therefore never takes a screenshot the user made afterwards.
struct ScreenshotFileMatcher: Sendable {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "tif", "tiff", "pdf", "heic", "gif", "bmp"]
    static let screenCaptureAttribute = "com.apple.metadata:kMDItemIsScreenCapture"

    let existingNames: Set<String>
    let startedAt: Date
    let namePrefix: String
    var creationTolerance: TimeInterval = 1
    var captureInterval: DateInterval?
    var timeZone: TimeZone = .current

    func matches(fileName: String, creationDate: Date?, isMarkedScreenCapture: @autoclosure () -> Bool) -> Bool {
        guard !existingNames.contains(fileName), !fileName.hasPrefix(".") else { return false }
        guard Self.imageExtensions.contains((fileName as NSString).pathExtension.lowercased()) else { return false }
        guard let creationDate, creationDate >= startedAt.addingTimeInterval(-creationTolerance) else { return false }
        guard fileName.hasPrefix(namePrefix) || isMarkedScreenCapture() else { return false }
        guard let captureInterval else { return true }
        let captureTimes = ScreenshotCaptureTime.candidates(in: fileName, timeZone: timeZone)
        guard !captureTimes.isEmpty else { return captureInterval.contains(creationDate) }
        return captureTimes.contains { captureInterval.contains($0) }
    }

    /// This matcher, restricted to captures made within `interval`.
    func capturedWithin(_ interval: DateInterval) -> Self {
        var matcher = self
        matcher.captureInterval = interval
        return matcher
    }

    func newScreenshots(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        ).filter { url in
            matches(
                fileName: url.lastPathComponent,
                creationDate: try? url.resourceValues(forKeys: [.creationDateKey]).creationDate,
                isMarkedScreenCapture: Self.isMarkedScreenCapture(url)
            )
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func existingNames(in directory: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
    }

    static func isMarkedScreenCapture(_ url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return getxattr(path, screenCaptureAttribute, nil, 0, 0, 0) >= 0
        }
    }
}

enum ScreenshotFileCopier {
    /// Copies each file into `folder`, never replacing an existing file.
    @discardableResult
    static func copy(_ sources: [URL], to folder: URL) throws -> [URL] {
        try sources.map { source in
            let destination = uniqueDestination(for: folder.appendingPathComponent(source.lastPathComponent))
            try FileManager.default.copyItem(at: source, to: destination)
            return destination
        }
    }

    /// Returns `url`, or "Name 2.ext", "Name 3.ext"… when that name is taken.
    static func uniqueDestination(for url: URL) -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else { return url }
        let folder = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        let pathExtension = url.pathExtension
        for index in 2...999 {
            let name = pathExtension.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(pathExtension)"
            let candidate = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return folder.appendingPathComponent("\(stem) \(UUID().uuidString).\(pathExtension)")
    }
}

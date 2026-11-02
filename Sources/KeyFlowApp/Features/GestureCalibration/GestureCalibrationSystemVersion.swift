import Foundation

/// The macOS release a calibration profile was measured on. The build is the
/// `ProductBuildVersion` (for example `24F74`), not the human-readable
/// version string, so a later point update is detectable.
struct GestureCalibrationSystemVersion: Equatable, Sendable {
    let majorVersion: Int
    let build: String

    static let current = Self(
        majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        build: productBuildVersion()
    )

    static func productBuildVersion(
        at url: URL = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
    ) -> String {
        guard
            let data = try? Data(contentsOf: url),
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
            let values = plist as? [String: Any],
            let build = values["ProductBuildVersion"] as? String,
            !build.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return "unknown" }
        return build
    }
}

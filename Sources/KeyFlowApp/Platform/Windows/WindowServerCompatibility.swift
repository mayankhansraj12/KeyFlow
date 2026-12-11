import Foundation

struct WindowServerCompatibilityContext: Sendable {
    let focusSymbolsAvailable: Bool
    let operatingSystemBuild: String
    let forceDisabled: Bool

    static func current(focusSymbolsAvailable: Bool) -> Self {
        Self(
            focusSymbolsAvailable: focusSymbolsAvailable,
            operatingSystemBuild: WindowServerSystemVersion.productBuildVersion,
            forceDisabled: ProcessInfo.processInfo.environment[
                WindowServerCompatibilityPolicy.disableEnvironmentKey
            ] == "1"
        )
    }
}

enum WindowServerFocusDecision: Equatable, Sendable {
    case allowed
    /// Private SkyLight focus is skipped and activation uses only public application
    /// activation and Accessibility focus.
    case fallback(String)
}

enum WindowServerCompatibilityPolicy {
    static let disableEnvironmentKey = "KEYFLOW_DISABLE_WINDOW_SERVER_FOCUS"

    // Add an affected build or prefix here to stop private SkyLight focus in the next signed
    // app build. The switcher keeps working through the public fallback activation path.
    static let blockedOperatingSystemBuildPrefixes: Set<String> = []

    static func evaluate(
        _ context: WindowServerCompatibilityContext,
        blockedBuildPrefixes: Set<String> = blockedOperatingSystemBuildPrefixes
    ) -> WindowServerFocusDecision {
        if context.forceDisabled {
            return .fallback("disabled by \(disableEnvironmentKey)")
        }
        if !context.focusSymbolsAvailable {
            return .fallback("SkyLight focus symbols are unavailable")
        }
        if blockedBuildPrefixes.contains(where: context.operatingSystemBuild.hasPrefix) {
            return .fallback("macOS build \(context.operatingSystemBuild) is blocked")
        }
        return .allowed
    }
}

private enum WindowServerSystemVersion {
    static let productBuildVersion: String = {
        let url = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
        guard
            let data = try? Data(contentsOf: url),
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
            let values = plist as? [String: Any],
            let build = values["ProductBuildVersion"] as? String
        else { return "unknown" }
        return build
    }()
}

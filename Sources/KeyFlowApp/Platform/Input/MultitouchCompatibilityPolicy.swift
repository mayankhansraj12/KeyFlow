import Foundation

enum MultitouchProviderIssue: Equatable, Sendable {
    case disabledByCompatibilityPolicy(String)
    case unvalidatedOperatingSystem(majorVersion: Int)
    case privateFrameworkUnavailable
    case requiredSymbolsUnavailable
    case defaultDeviceUnavailable
    case invalidCallback
    case startFailed
    case implausibleFrames

    var userFacingDescription: String {
        switch self {
        case let .disabledByCompatibilityPolicy(reason): reason
        case let .unvalidatedOperatingSystem(majorVersion):
            "Not yet validated on macOS \(majorVersion)"
        case .privateFrameworkUnavailable: "Private multitouch framework unavailable"
        case .requiredSymbolsUnavailable: "Required multitouch APIs unavailable"
        case .defaultDeviceUnavailable: "No compatible trackpad found"
        case .invalidCallback: "Multitouch callback rejected"
        case .startFailed: "Multitouch provider could not start"
        case .implausibleFrames: "Trackpad data did not match the supported format"
        }
    }

    var diagnosticsDescription: String {
        switch self {
        case let .disabledByCompatibilityPolicy(reason): "disabled by compatibility policy: \(reason)"
        case let .unvalidatedOperatingSystem(majorVersion): "unvalidated macOS \(majorVersion)"
        case .privateFrameworkUnavailable: "private framework unavailable"
        case .requiredSymbolsUnavailable: "required symbols unavailable"
        case .defaultDeviceUnavailable: "default device unavailable"
        case .invalidCallback: "invalid callback"
        case .startFailed: "start failed"
        case .implausibleFrames: "implausible frames"
        }
    }

    /// Device conditions that can change while KeyFlow runs (a trackpad connecting
    /// late or a start racing device enumeration). Every other issue is fixed for
    /// this launch, and implausible frames fail closed until relaunch.
    var isRecoverable: Bool {
        self == .defaultDeviceUnavailable || self == .startFailed
    }
}

struct MultitouchCompatibilityContext: Sendable {
    static let allowUnvalidatedOperatingSystemKey = "multitouch.allowUnvalidatedOperatingSystem"

    let operatingSystemVersion: OperatingSystemVersion
    let operatingSystemBuild: String
    let forceDisabled: Bool
    let allowsUnvalidatedOperatingSystem: Bool

    init(
        operatingSystemVersion: OperatingSystemVersion,
        operatingSystemBuild: String,
        forceDisabled: Bool,
        allowsUnvalidatedOperatingSystem: Bool = false
    ) {
        self.operatingSystemVersion = operatingSystemVersion
        self.operatingSystemBuild = operatingSystemBuild
        self.forceDisabled = forceDisabled
        self.allowsUnvalidatedOperatingSystem = allowsUnvalidatedOperatingSystem
    }

    static var current: Self {
        Self(
            operatingSystemVersion: ProcessInfo.processInfo.operatingSystemVersion,
            operatingSystemBuild: SystemVersionMetadata.productBuildVersion,
            forceDisabled: ProcessInfo.processInfo.environment["KEYFLOW_DISABLE_RAW_MULTITOUCH"] == "1",
            allowsUnvalidatedOperatingSystem: UserDefaults.standard.bool(
                forKey: allowUnvalidatedOperatingSystemKey
            )
        )
    }
}

enum MultitouchCompatibilityDecision: Equatable, Sendable {
    case allowed
    case disabled(String)
    case unvalidatedOperatingSystem(majorVersion: Int)
}

enum MultitouchCompatibilityPolicy {
    static let minimumSupportedMajorVersion = 15
    // The private MTTouch layout has been validated through this release. A newer
    // major release keeps the provider off until it is revalidated or the user opts
    // in with the `multitouch.allowUnvalidatedOperatingSystem` default.
    static let maximumValidatedMajorVersion = 27

    // Add an affected build or prefix here to stop the private provider in the
    // next signed app build while leaving keyboard input fully operational.
    static let blockedOperatingSystemBuildPrefixes: Set<String> = []

    static func evaluate(
        _ context: MultitouchCompatibilityContext,
        blockedBuildPrefixes: Set<String> = blockedOperatingSystemBuildPrefixes
    ) -> MultitouchCompatibilityDecision {
        if context.forceDisabled {
            return .disabled("disabled by KEYFLOW_DISABLE_RAW_MULTITOUCH")
        }
        let majorVersion = context.operatingSystemVersion.majorVersion
        if majorVersion < minimumSupportedMajorVersion {
            return .disabled("macOS \(minimumSupportedMajorVersion) or later is required")
        }
        if blockedBuildPrefixes.contains(where: context.operatingSystemBuild.hasPrefix) {
            return .disabled("macOS build \(context.operatingSystemBuild) is blocked")
        }
        if majorVersion > maximumValidatedMajorVersion, !context.allowsUnvalidatedOperatingSystem {
            return .unvalidatedOperatingSystem(majorVersion: majorVersion)
        }
        return .allowed
    }
}

private enum SystemVersionMetadata {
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

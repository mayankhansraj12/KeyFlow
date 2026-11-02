import Foundation

public enum GestureCalibrationProfileError: Error, Equatable, Sendable {
    case unsupportedProfileVersion(Int)
    case unsupportedAlgorithmVersion(Int)
    case invalidAcceptedTrialCount(Int)
    case missingCompletedTrialKinds
    case invalidOperatingSystem
    case invalidCalibrationDate
}

/// Why an applied profile should be reviewed. The profile stays active.
public enum GestureCalibrationReviewReason: Equatable, Sendable {
    case operatingSystemUpgraded(calibratedMajorVersion: Int, currentMajorVersion: Int)
    case operatingSystemUpdated(calibratedBuild: String, currentBuild: String)
}

public struct GestureCalibrationProfile: Codable, Equatable, Sendable {
    /// Version 2 stores `ProductBuildVersion` in `operatingSystemBuild`.
    public static let currentProfileVersion = 2
    /// Version 2 derives activation from resting versus intentional travel,
    /// per-contact noise, and replay-gated field groups. Older profiles fail
    /// closed to production defaults.
    public static let currentAlgorithmVersion = 2

    public let profileVersion: Int
    public let algorithmVersion: Int
    public let thresholds: GestureRecognitionThresholds
    public let quality: GestureCalibrationQuality
    public let calibratedAt: Date
    public let operatingSystemMajorVersion: Int
    /// The macOS `ProductBuildVersion`, for example `24F74`.
    public let operatingSystemBuild: String
    public let acceptedTrialCount: Int
    public let completedTrialKinds: [GestureCalibrationTrialKind]

    public init(
        profileVersion: Int = Self.currentProfileVersion,
        algorithmVersion: Int = Self.currentAlgorithmVersion,
        thresholds: GestureRecognitionThresholds,
        quality: GestureCalibrationQuality,
        calibratedAt: Date,
        operatingSystemMajorVersion: Int,
        operatingSystemBuild: String,
        acceptedTrialCount: Int,
        completedTrialKinds: [GestureCalibrationTrialKind]
    ) throws {
        guard profileVersion == Self.currentProfileVersion else {
            throw GestureCalibrationProfileError.unsupportedProfileVersion(profileVersion)
        }
        guard algorithmVersion == Self.currentAlgorithmVersion else {
            throw GestureCalibrationProfileError.unsupportedAlgorithmVersion(algorithmVersion)
        }
        guard (1...128).contains(acceptedTrialCount) else {
            throw GestureCalibrationProfileError.invalidAcceptedTrialCount(acceptedTrialCount)
        }
        let normalizedKinds = GestureCalibrationTrialKind.allCases.filter(completedTrialKinds.contains)
        guard !normalizedKinds.isEmpty else {
            throw GestureCalibrationProfileError.missingCompletedTrialKinds
        }
        let normalizedBuild = operatingSystemBuild.trimmingCharacters(in: .whitespacesAndNewlines)
        guard operatingSystemMajorVersion > 0, !normalizedBuild.isEmpty, normalizedBuild.count <= 128 else {
            throw GestureCalibrationProfileError.invalidOperatingSystem
        }
        guard calibratedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw GestureCalibrationProfileError.invalidCalibrationDate
        }

        self.profileVersion = profileVersion
        self.algorithmVersion = algorithmVersion
        self.thresholds = thresholds
        self.quality = quality
        self.calibratedAt = calibratedAt
        self.operatingSystemMajorVersion = operatingSystemMajorVersion
        self.operatingSystemBuild = normalizedBuild
        self.acceptedTrialCount = acceptedTrialCount
        self.completedTrialKinds = normalizedKinds
    }

    /// A profile measured on another macOS release may no longer match the
    /// trackpad driver; it keeps applying, but the user should recalibrate.
    public func reviewReason(
        currentMajorVersion: Int,
        currentBuild: String
    ) -> GestureCalibrationReviewReason? {
        if currentMajorVersion != operatingSystemMajorVersion {
            return .operatingSystemUpgraded(
                calibratedMajorVersion: operatingSystemMajorVersion,
                currentMajorVersion: currentMajorVersion
            )
        }
        let build = currentBuild.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !build.isEmpty, build != operatingSystemBuild else { return nil }
        return .operatingSystemUpdated(calibratedBuild: operatingSystemBuild, currentBuild: build)
    }

    private enum CodingKeys: String, CodingKey {
        case profileVersion
        case algorithmVersion
        case thresholds
        case quality
        case calibratedAt
        case operatingSystemMajorVersion
        case operatingSystemBuild
        case acceptedTrialCount
        case completedTrialKinds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            profileVersion: container.decode(Int.self, forKey: .profileVersion),
            algorithmVersion: container.decode(Int.self, forKey: .algorithmVersion),
            thresholds: container.decode(GestureRecognitionThresholds.self, forKey: .thresholds),
            quality: container.decode(GestureCalibrationQuality.self, forKey: .quality),
            calibratedAt: container.decode(Date.self, forKey: .calibratedAt),
            operatingSystemMajorVersion: container.decode(Int.self, forKey: .operatingSystemMajorVersion),
            operatingSystemBuild: container.decode(String.self, forKey: .operatingSystemBuild),
            acceptedTrialCount: container.decode(Int.self, forKey: .acceptedTrialCount),
            completedTrialKinds: container.decode([GestureCalibrationTrialKind].self, forKey: .completedTrialKinds)
        )
    }
}

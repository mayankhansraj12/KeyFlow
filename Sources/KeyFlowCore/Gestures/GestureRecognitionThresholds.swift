import Foundation

public struct GestureRecognitionThresholds: Codable, Equatable, Sendable {
    public let contactUpgradeMaximumMovement: Double
    public let horizontalActivationDistance: Double
    public let verticalActivationDistance: Double
    public let axisDominanceRatio: Double
    public let horizontalUpdateDistance: Double
    public let verticalDeltaNoiseFloor: Double
    public let tapMaximumDuration: TimeInterval
    public let tapMaximumMovement: Double

    public init(
        contactUpgradeMaximumMovement: Double = Defaults.contactUpgradeMaximumMovement,
        horizontalActivationDistance: Double = Defaults.horizontalActivationDistance,
        verticalActivationDistance: Double = Defaults.verticalActivationDistance,
        axisDominanceRatio: Double = Defaults.axisDominanceRatio,
        horizontalUpdateDistance: Double = Defaults.horizontalUpdateDistance,
        verticalDeltaNoiseFloor: Double = Defaults.verticalDeltaNoiseFloor,
        tapMaximumDuration: TimeInterval = Defaults.tapMaximumDuration,
        tapMaximumMovement: Double = Defaults.tapMaximumMovement
    ) {
        self.contactUpgradeMaximumMovement = Self.sanitize(
            contactUpgradeMaximumMovement,
            fallback: Defaults.contactUpgradeMaximumMovement,
            range: Limits.contactUpgradeMaximumMovement
        )
        self.horizontalActivationDistance = Self.sanitize(
            horizontalActivationDistance,
            fallback: Defaults.horizontalActivationDistance,
            range: Limits.horizontalActivationDistance
        )
        self.verticalActivationDistance = Self.sanitize(
            verticalActivationDistance,
            fallback: Defaults.verticalActivationDistance,
            range: Limits.verticalActivationDistance
        )
        self.axisDominanceRatio = Self.sanitize(
            axisDominanceRatio,
            fallback: Defaults.axisDominanceRatio,
            range: Limits.axisDominanceRatio
        )
        self.horizontalUpdateDistance = Self.sanitize(
            horizontalUpdateDistance,
            fallback: Defaults.horizontalUpdateDistance,
            range: Limits.horizontalUpdateDistance
        )
        self.verticalDeltaNoiseFloor = Self.sanitize(
            verticalDeltaNoiseFloor,
            fallback: Defaults.verticalDeltaNoiseFloor,
            range: Limits.verticalDeltaNoiseFloor
        )
        self.tapMaximumDuration = Self.sanitize(
            tapMaximumDuration,
            fallback: Defaults.tapMaximumDuration,
            range: Limits.tapMaximumDuration
        )
        self.tapMaximumMovement = Self.sanitize(
            tapMaximumMovement,
            fallback: Defaults.tapMaximumMovement,
            range: Limits.tapMaximumMovement
        )
    }

    public static let productionDefault = GestureRecognitionThresholds()

    private enum CodingKeys: String, CodingKey {
        case contactUpgradeMaximumMovement
        case horizontalActivationDistance
        case verticalActivationDistance
        case axisDominanceRatio
        case horizontalUpdateDistance
        case verticalDeltaNoiseFloor
        case tapMaximumDuration
        case tapMaximumMovement
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            contactUpgradeMaximumMovement: try container.decodeIfPresent(
                Double.self,
                forKey: .contactUpgradeMaximumMovement
            ) ?? Defaults.contactUpgradeMaximumMovement,
            horizontalActivationDistance: try container.decodeIfPresent(
                Double.self,
                forKey: .horizontalActivationDistance
            ) ?? Defaults.horizontalActivationDistance,
            verticalActivationDistance: try container.decodeIfPresent(
                Double.self,
                forKey: .verticalActivationDistance
            ) ?? Defaults.verticalActivationDistance,
            axisDominanceRatio: try container.decodeIfPresent(
                Double.self,
                forKey: .axisDominanceRatio
            ) ?? Defaults.axisDominanceRatio,
            horizontalUpdateDistance: try container.decodeIfPresent(
                Double.self,
                forKey: .horizontalUpdateDistance
            ) ?? Defaults.horizontalUpdateDistance,
            verticalDeltaNoiseFloor: try container.decodeIfPresent(
                Double.self,
                forKey: .verticalDeltaNoiseFloor
            ) ?? Defaults.verticalDeltaNoiseFloor,
            tapMaximumDuration: try container.decodeIfPresent(
                TimeInterval.self,
                forKey: .tapMaximumDuration
            ) ?? Defaults.tapMaximumDuration,
            tapMaximumMovement: try container.decodeIfPresent(
                Double.self,
                forKey: .tapMaximumMovement
            ) ?? Defaults.tapMaximumMovement
        )
    }

    enum Limits {
        static let contactUpgradeMaximumMovement = 0.010...0.030
        static let horizontalActivationDistance = 0.006...0.025
        static let verticalActivationDistance = 0.004...0.020
        static let axisDominanceRatio = 1.15...2.00
        static let horizontalUpdateDistance = 0.002...0.008
        static let verticalDeltaNoiseFloor = 0.0005...0.004
        static let tapMaximumDuration = 0.30...0.70
        static let tapMaximumMovement = 0.015...0.050
    }

    @usableFromInline
    enum Defaults {
        @usableFromInline static let contactUpgradeMaximumMovement = 0.025
        @usableFromInline static let horizontalActivationDistance = 0.008
        @usableFromInline static let verticalActivationDistance = 0.006
        @usableFromInline static let axisDominanceRatio = 1.25
        @usableFromInline static let horizontalUpdateDistance = 0.003
        @usableFromInline static let verticalDeltaNoiseFloor = 0.001
        @usableFromInline static let tapMaximumDuration = 0.55
        @usableFromInline static let tapMaximumMovement = 0.05
    }

    private static func sanitize(
        _ value: Double,
        fallback: Double,
        range: ClosedRange<Double>
    ) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

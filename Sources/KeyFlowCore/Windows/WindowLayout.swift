/// Where a window layout action puts the focused window.
public enum WindowLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case leftThird
    case centerThird
    case rightThird
    case leftTwoThirds
    case rightTwoThirds
    case maximize
    case center
    case restore
    case nextDisplay
    case previousDisplay

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .leftHalf: "Left Half"
        case .rightHalf: "Right Half"
        case .topHalf: "Top Half"
        case .bottomHalf: "Bottom Half"
        case .topLeft: "Top Left"
        case .topRight: "Top Right"
        case .bottomLeft: "Bottom Left"
        case .bottomRight: "Bottom Right"
        case .leftThird: "Left Third"
        case .centerThird: "Center Third"
        case .rightThird: "Right Third"
        case .leftTwoThirds: "Left Two Thirds"
        case .rightTwoThirds: "Right Two Thirds"
        case .maximize: "Maximize"
        case .center: "Center"
        case .restore: "Restore"
        case .nextDisplay: "Next Display"
        case .previousDisplay: "Previous Display"
        }
    }

    /// The region of the screen as fractions: x, y (from the top), width, height.
    var region: (x: Double, y: Double, width: Double, height: Double)? {
        switch self {
        case .leftHalf: (0, 0, 0.5, 1)
        case .rightHalf: (0.5, 0, 0.5, 1)
        case .topHalf: (0, 0, 1, 0.5)
        case .bottomHalf: (0, 0.5, 1, 0.5)
        case .topLeft: (0, 0, 0.5, 0.5)
        case .topRight: (0.5, 0, 0.5, 0.5)
        case .bottomLeft: (0, 0.5, 0.5, 0.5)
        case .bottomRight: (0.5, 0.5, 0.5, 0.5)
        case .leftThird: (0, 0, 1.0 / 3, 1)
        case .centerThird: (1.0 / 3, 0, 1.0 / 3, 1)
        case .rightThird: (2.0 / 3, 0, 1.0 / 3, 1)
        case .leftTwoThirds: (0, 0, 2.0 / 3, 1)
        case .rightTwoThirds: (1.0 / 3, 0, 2.0 / 3, 1)
        case .maximize: (0, 0, 1, 1)
        case .center, .restore, .nextDisplay, .previousDisplay: nil
        }
    }

    /// Whether the layout places the window in a fixed region or centres it,
    /// as opposed to restoring it or moving it to another display.
    public var placesWindow: Bool { region != nil || self == .center }

    /// Halves that change size when the same layout is repeated.
    var cyclesSize: Bool {
        [.leftHalf, .rightHalf, .topHalf, .bottomHalf].contains(self)
    }
}

/// A rectangle in global screen points with a top-left origin, as
/// Accessibility reports window frames.
public struct LayoutRect: Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    public func contains(x pointX: Double, y pointY: Double) -> Bool {
        pointX >= x && pointX < x + width && pointY >= y && pointY < y + height
    }
}

/// What happens when the same layout is repeated within two seconds.
public enum WindowRepeatBehavior: String, Codable, CaseIterable, Identifiable, Sendable {
    case cycleSizes
    case moveToNextDisplay
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cycleSizes: "Cycle One Half, Two Thirds, One Third"
        case .moveToNextDisplay: "Move to the Next Display"
        case .none: "Do Nothing"
        }
    }
}

/// Window layout preferences, stored with the application preferences.
public struct WindowManagementSettings: Codable, Equatable, Sendable {
    public static let gapRange = 0...32

    public var gapPoints: Int
    public var repeatBehavior: WindowRepeatBehavior

    public init(gapPoints: Int = 0, repeatBehavior: WindowRepeatBehavior = .cycleSizes) {
        self.gapPoints = min(max(gapPoints, Self.gapRange.lowerBound), Self.gapRange.upperBound)
        self.repeatBehavior = repeatBehavior
    }

    public static let `default` = WindowManagementSettings()

    private enum CodingKeys: String, CodingKey {
        case gapPoints
        case repeatBehavior
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            gapPoints: try container.decodeIfPresent(Int.self, forKey: .gapPoints) ?? 0,
            repeatBehavior: (try? container.decodeIfPresent(WindowRepeatBehavior.self, forKey: .repeatBehavior))
                .flatMap(\.self) ?? .cycleSizes
        )
    }
}

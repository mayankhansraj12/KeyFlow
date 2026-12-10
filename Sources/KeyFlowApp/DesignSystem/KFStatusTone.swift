import SwiftUI

/// The meaning of a status. Green, orange, and red only ever express state,
/// and always appear together with a symbol and text.
enum KFStatusTone: CaseIterable, Sendable {
    case positive
    case caution
    case critical
    case info
    case neutral

    var color: Color {
        switch self {
        case .positive: .green
        case .caution: .orange
        case .critical: .red
        case .info: .accentColor
        case .neutral: .secondary
        }
    }

    var symbol: String {
        switch self {
        case .positive: "checkmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .critical: "xmark.octagon.fill"
        case .info: "info.circle.fill"
        case .neutral: "circle.fill"
        }
    }
}

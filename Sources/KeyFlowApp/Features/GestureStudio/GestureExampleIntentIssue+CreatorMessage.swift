import Foundation
import KeyFlowCore

extension GestureExampleIntentIssue {
    var creatorMessage: String {
        switch self {
        case .incomplete:
            "The contact sequence did not finish with a complete lift."
        case let .wrongFingerCount(expected, actual):
            "Expected \(expected) fingers, but detected \(actual)."
        case let .initialZoneMismatch(expected, actual):
            "Start in the \(expected.displayLabel.lowercased()) zone; this attempt began in \(actual.displayLabel.lowercased())."
        case let .tapDurationExceeded(maximum, actual):
            "Lift sooner: \(milliseconds(actual)) ms recorded; maximum \(milliseconds(maximum)) ms."
        case let .movementExceeded(maximum, actual):
            "Keep steadier: movement \(percent(actual)); maximum \(percent(maximum))."
        case .physicalClickMissing:
            "No physical click was detected. Press until the trackpad clicks, then release."
        case let .holdTooShort(minimum, actual):
            "Hold longer: \(milliseconds(actual)) ms recorded; minimum \(milliseconds(minimum)) ms."
        case let .translationTooShort(minimum, actual):
            "Move farther: distance \(percent(actual)); minimum \(percent(minimum))."
        case let .directionMismatch(expected, alignment):
            "Move \(expected.rawValue): directional match was \(percent(alignment)); minimum 55%."
        case let .scaleTooSmall(minimum, actual):
            "Change the finger spacing more: \(percent(actual)); minimum \(percent(minimum))."
        case let .scaleDirectionMismatch(expected, _):
            "The spacing moved the wrong way. Perform a clear \(expected.rawValue)."
        case let .rotationTooSmall(minimum, actual):
            "Rotate farther: \(degrees(actual)); minimum \(degrees(minimum))."
        case let .rotationDirectionMismatch(expected, _):
            "The rotation moved the wrong way. Rotate \(expected.rawValue)."
        case let .releaseOrderIncomplete(expectedCount, actual):
            "Lift all \(expectedCount) contacts one at a time. Detected order: \(actual.map(String.init).joined(separator: " → "))."
        case let .liftsNotSeparated(minimumGap, actual):
            "Pause between lifts: the shortest gap was \(milliseconds(actual)) ms; at least \(milliseconds(minimumGap)) ms is needed."
        case let .shapePointCountTooSmall(minimum, actual):
            "Draw a longer path: \(actual) samples recorded; at least \(minimum) required."
        case let .shapeTravelTooShort(minimum, actual):
            "Draw farther: path travel \(percent(actual)); minimum \(percent(minimum))."
        }
    }

    private func milliseconds(_ value: TimeInterval) -> Int {
        Int((value * 1_000).rounded())
    }

    private func percent(_ value: Double) -> String {
        let scaled = value * 100
        return abs(scaled) < 1 && scaled != 0
            ? String(format: "%.1f%%", scaled)
            : "\(Int(scaled.rounded()))%"
    }

    private func degrees(_ radians: Double) -> String {
        "\(Int((radians * 180 / .pi).rounded()))°"
    }
}

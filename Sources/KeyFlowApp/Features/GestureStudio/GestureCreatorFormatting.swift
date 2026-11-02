import Foundation
import KeyFlowCore

extension CustomGestureActivation {
    var creatorLabel: String {
        switch self {
        case .discrete: "Once on Match"
        case .continuousOneAxis: "Continuous Axis"
        case .continuousTwoAxis: "2D Control"
        case .staged: "Staged"
        }
    }

    var creatorExplanation: String {
        switch self {
        case .discrete: "Runs the assigned action once."
        case .continuousOneAxis: "Streams movement along the recorded axis."
        case .continuousTwoAxis: "Streams horizontal and vertical movement."
        case .staged: "Runs after the ordered stages complete."
        }
    }
}

extension CompiledGesturePrimitive {
    var summary: String {
        switch self {
        case let .tap(duration, movement):
            "Tap • ≤ \(duration.formatted(.number.precision(.fractionLength(2)))) s • drift \(movement.formatted(.number.precision(.fractionLength(3))))"
        case let .physicalClick(duration, movement):
            "Physical click • ≤ \(duration.formatted(.number.precision(.fractionLength(2)))) s • drift \(movement.formatted(.number.precision(.fractionLength(3))))"
        case let .hold(duration, movement, maximumDuration):
            "Hold • \(duration.formatted(.number.precision(.fractionLength(2))))–\(maximumDuration.formatted(.number.precision(.fractionLength(2)))) s • drift \(movement.formatted(.number.precision(.fractionLength(3))))"
        case let .translation(direction, distance, alignment, _):
            "\(direction.rawValue.capitalized) • distance \(distance.formatted(.number.precision(.fractionLength(3)))) • alignment \(alignment.formatted(.number.precision(.fractionLength(2))))"
        case let .scale(direction, delta, _):
            "\(direction.rawValue.capitalized) • scale delta \(delta.formatted(.number.precision(.fractionLength(2))))"
        case let .rotation(direction, radians, _):
            "\(direction.rawValue.capitalized) • \((radians * 180 / .pi).formatted(.number.precision(.fractionLength(0))))°"
        case let .zone(start, end):
            "Zone • \(start?.rawValue ?? "Any") → \(end?.rawValue ?? "Any")"
        case let .contactSequence(releaseOrder, duration):
            "Sequential lift • \(releaseOrder.map(String.init).joined(separator: " → ")) • ≤ \(duration.formatted(.number.precision(.fractionLength(2)))) s"
        case let .shape(template, duration):
            "Shape • \(template.points.count) points • ≤ \(duration.formatted(.number.precision(.fractionLength(2)))) s"
        }
    }
}

extension GestureTestLabOutcome {
    var label: String {
        switch self {
        case .passed: "Pass"
        case .needsMoreExamples: "Needs examples"
        case .failed: "Needs refinement"
        case .ambiguous: "Ambiguous"
        case .conflict: "Conflict"
        }
    }
}

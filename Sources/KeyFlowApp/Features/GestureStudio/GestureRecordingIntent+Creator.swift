import Foundation
import KeyFlowCore

extension GestureRecordingIntent {
    var creatorTitle: String {
        switch self {
        case .tap: "Tap"
        case .physicalClick: "Physical Click"
        case .hold: "Hold"
        case let .translation(direction): direction.creatorTitle
        case let .scale(direction): direction == .pinch ? "Pinch" : "Spread"
        case let .rotation(direction):
            direction == .clockwise ? "Clockwise Rotation" : "Counterclockwise Rotation"
        case .contactSequence: "Sequential Finger Lift"
        case .shape: "Custom Path"
        }
    }

    var creatorInstruction: String {
        switch self {
        case .tap: "Repeat the same tap naturally, then lift."
        case .physicalClick: "Repeat the physical click, release the press, then lift."
        case .hold: "Repeat the same steady hold, then lift."
        case .translation: "Repeat the same recorded movement and direction, then lift."
        case .scale: "Repeat the same change in finger spacing, then lift."
        case .rotation: "Repeat the same rotation, then lift."
        case .contactSequence: "Lift the contacts one at a time in the same order, pausing between lifts."
        case .shape: "Trace the same custom path naturally, then lift."
        }
    }

    var creatorExplanation: String {
        switch self {
        case .tap: "KeyFlow observed a short, stationary contact and lift."
        case .physicalClick: "KeyFlow observed a physical trackpad press within the touch lifecycle."
        case .hold: "KeyFlow observed a stationary contact held over time."
        case let .translation(direction):
            "KeyFlow learned the recorded group movement toward \(direction.creatorDirectionPhrase)."
        case let .scale(direction):
            "KeyFlow learned that finger spacing moves \(direction == .pinch ? "inward" : "outward")."
        case let .rotation(direction):
            "KeyFlow learned a \(direction.rawValue) group rotation."
        case .contactSequence: "KeyFlow observed contacts lifting separately in a stable order."
        case .shape: "KeyFlow learned the complete centroid trajectory as a normalized custom path."
        }
    }

    var supportedActivations: [CustomGestureActivation] {
        switch self {
        case let .translation(direction):
            // Inference learns one concrete direction, which can stream along
            // its axis; two-axis control is not something it can learn.
            direction == .any ? [.discrete] : [.discrete, .continuousOneAxis]
        case .tap, .physicalClick, .hold, .scale, .rotation, .contactSequence, .shape:
            [.discrete]
        }
    }
}

extension GestureIntentInferenceEvidence {
    var creatorSummary: String {
        let duration = Int((self.duration * 1_000).rounded())
        let travel = Int((centroidTravel * 100).rounded())
        return "\(duration) ms • path travel \(travel)%"
    }
}

private extension GestureTranslationDirection {
    var creatorTitle: String {
        switch self {
        case .left: "Leftward Movement"
        case .right: "Rightward Movement"
        case .up: "Upward Movement"
        case .down: "Downward Movement"
        case .upperLeft: "Upper-Left Movement"
        case .upperRight: "Upper-Right Movement"
        case .lowerLeft: "Lower-Left Movement"
        case .lowerRight: "Lower-Right Movement"
        case .horizontal: "Horizontal Movement"
        case .vertical: "Vertical Movement"
        case .any: "Free Movement"
        }
    }

    var creatorDirectionPhrase: String {
        switch self {
        case .left: "the left"
        case .right: "the right"
        case .up: "the top"
        case .down: "the bottom"
        case .upperLeft: "the upper left"
        case .upperRight: "the upper right"
        case .lowerLeft: "the lower left"
        case .lowerRight: "the lower right"
        case .horizontal: "the horizontal axis"
        case .vertical: "the vertical axis"
        case .any: "a free two-dimensional path"
        }
    }
}

import KeyFlowCore

extension CustomGestureDefinition {
    var gestureSymbolName: String {
        guard let primitive = stages.first?.primitive else { return "questionmark" }
        return primitive.gestureSymbolName
    }

    var conciseBehavior: String {
        let stageLabels = stages.map { $0.primitive.conciseLabel }
        return stageLabels.joined(separator: " → ")
    }

    var fingerCountLabel: String {
        if fingerRange.minimum == fingerRange.maximum {
            return "\(fingerRange.minimum) fingers"
        }
        return "\(fingerRange.minimum)–\(fingerRange.maximum) fingers"
    }

    var qualificationLabel: String {
        switch qualification.state {
        case .draft: "Draft"
        case .qualified:
            if !isQualifiedForCurrentRecognizer {
                "Needs Retest"
            } else if qualification.verificationLevel == .safetyTested {
                "Qualified · Safety Tested"
            } else {
                "Qualified · Positive Examples"
            }
        case .needsRetest: "Needs Retest"
        case .unsupported: "Unavailable"
        }
    }

    /// Test Lab can run qualified gestures and requalify edited ones.
    var canOpenInTestLab: Bool {
        isQualifiedForCurrentRecognizer || needsRequalification
    }
}

/// Whether a saved gesture actually runs, derived from the same compiler the
/// runtime uses, so the Library never shows a dead gesture as working.
enum GestureRuntimeStatus: Equatable {
    case off
    case running
    case needsRetest
    case notRunning(reason: String)

    init(definition: CustomGestureDefinition, rejection: CustomGestureCompilationRejection?) {
        guard definition.isEnabled else {
            self = .off
            return
        }
        switch rejection {
        case nil:
            self = .running
        case .notQualified, .qualificationVersionMismatch:
            self =
                definition.qualification.state == .unsupported
                ? .notRunning(reason: "This gesture uses settings this version of KeyFlow cannot run.")
                : .needsRetest
        case .invalid:
            self = .notRunning(reason: "Its saved settings are no longer valid. Re-teach or delete it.")
        case .duplicateIdentifier:
            self = .notRunning(reason: "Another saved gesture has the same identifier.")
        case .collectionLimitExceeded:
            self = .notRunning(reason: "My Gestures holds more gestures than KeyFlow can run.")
        case .runtimeSupportPending:
            self = .notRunning(reason: "It needs a supported action before it can run.")
        }
    }

    var label: String? {
        switch self {
        case .off: nil
        case .running: "On"
        case .needsRetest: "Needs Retest"
        case .notRunning: "Not Running"
        }
    }

    var explanation: String? {
        switch self {
        case .off, .running: nil
        case .needsRetest:
            "Enabled, but not running: recognition changed or KeyFlow's recognizer was updated. Pass Test Lab again to resume it."
        case let .notRunning(reason): "Enabled, but not running. \(reason)"
        }
    }
}

extension CustomGesturePrimitive {
    var shapeTemplate: GestureShapeTemplate? {
        guard case let .shape(template) = self else { return nil }
        return template
    }

    var gestureSymbolName: String {
        switch self {
        case .tap: "hand.tap"
        case .physicalClick: "hand.point.up.braille"
        case .hold: "hand.raised"
        case .translation: "arrow.up.and.down.and.arrow.left.and.right"
        case .scale: "arrow.up.left.and.arrow.down.right"
        case .rotation: "rotate.right"
        case .zone: "square.grid.3x3"
        case .contactSequence: "hand.draw"
        case .shape: "scribble.variable"
        case .unsupported: "questionmark.diamond"
        }
    }

    var conciseLabel: String {
        switch self {
        case .tap: "Tap"
        case .physicalClick: "Physical Click"
        case .hold: "Hold"
        case let .translation(direction, _, _): direction.rawValue.titleCasedGestureValue
        case let .scale(direction, _): direction.rawValue.titleCasedGestureValue
        case let .rotation(direction, _): direction.rawValue.titleCasedGestureValue
        case let .zone(end): "Zone to \(end?.rawValue.titleCasedGestureValue ?? "Any")"
        case let .contactSequence(releaseOrder):
            "Lift \(releaseOrder.map(String.init).joined(separator: " → "))"
        case .shape: "Shape"
        case let .unsupported(kind): "Unsupported \(kind)"
        }
    }
}

extension GestureSurfaceZone {
    var displayLabel: String {
        rawValue
            .replacingOccurrences(
                of: "([a-z])([A-Z])",
                with: "$1 $2",
                options: .regularExpression
            )
            .capitalized
    }
}

extension CustomGestureCoexistence {
    var displayLabel: String {
        switch self {
        case .lateSuppression: "Preserve macOS until match"
        case .earlyReservation: "Reserve from contact start"
        }
    }
}

private extension String {
    var titleCasedGestureValue: String {
        replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            .capitalized
    }
}

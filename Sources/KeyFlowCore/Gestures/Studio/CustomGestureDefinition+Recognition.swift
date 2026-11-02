import Foundation

public extension CustomGestureQualification {
    /// A saved gesture whose recognition changed after its last Test Lab pass.
    /// The compiler never runs it until Test Lab writes a new qualification.
    static var needsRetest: CustomGestureQualification {
        CustomGestureQualification(state: .needsRetest)
    }
}

public extension CustomGestureDefinition {
    /// Whether `other` recognizes contacts exactly like this definition. The
    /// name, action, enablement, ordering and revision do not take part.
    func hasSameRecognition(as other: CustomGestureDefinition) -> Bool {
        definitionVersion == other.definitionVersion
            && fingerRange == other.fingerRange
            && stages == other.stages
            && activation == other.activation
            && coexistence == other.coexistence
    }

    /// Whether the stored qualification is valid for the current recognizer.
    var isQualifiedForCurrentRecognizer: Bool {
        qualification.state == .qualified
            && qualification.algorithmVersion == CustomGestureQualification.currentAlgorithmVersion
    }

    /// Whether Test Lab can qualify this saved definition again: its
    /// recognition was edited, or it was qualified by an older recognizer.
    var needsRequalification: Bool {
        switch qualification.state {
        case .needsRetest: true
        case .qualified: !isQualifiedForCurrentRecognizer
        case .draft, .unsupported: false
        }
    }
}

import KeyFlowCore

extension GestureCreatorView {
    var stageTitle: String {
        switch creator.stage {
        case .configure: "Record Your Gesture"
        case .positiveExamples: creator.inferredPattern == nil ? "Learning Pattern" : "Repeat Learned Pattern"
        case .qualified: "Review"
        case .needsRefinement: "Test Lab Result"
        case .saved: "Saved"
        }
    }

    var stageIcon: String {
        switch creator.stage {
        case .configure, .positiveExamples: "waveform.path"
        case .qualified: "checkmark.seal"
        case .needsRefinement: "exclamationmark.triangle"
        case .saved: "checkmark.circle"
        }
    }

    var recordButtonTitle: String {
        return "Record Positive Example \(creator.currentExampleCount + 1)"
    }

    var stageExplanation: String {
        switch creator.stage {
        case .configure:
            creator.isEditingExistingGesture
                ? "Choose the replacement settings, then record the gesture again. The current saved version is not changed during editing."
                : "Choose the finger count, then record the gesture itself. There is no preset pattern to select."
        case .positiveExamples:
            creator.inferredPattern == nil
                ? "The first complete recording determines the gesture family, direction, and path behavior."
                : "Repeat the learned pattern naturally \(creator.currentExampleTarget) times in total so KeyFlow can derive stable bounds."
        case .qualified:
            "The gesture passed replay and conflict checks. Choose its action and save it."
        case .needsRefinement:
            creator.blockingConflict == nil
                ? "The draft was too broad or inconsistent. Use the result below to choose the correct recovery."
                : "The recorded examples passed, but this gesture shares an active input space. Resolve the named conflict before qualification."
        case .saved:
            creator.isEditingExistingGesture
                ? "The verified replacement is now stored in My Gestures."
                : "The processed definition is now stored in My Gestures."
        }
    }

    var creationStep: Int {
        switch creator.stage {
        case .configure: 0
        case .positiveExamples: 1
        case .needsRefinement: 2
        case .qualified, .saved: 3
        }
    }

    var qualificationTitle: String {
        guard let qualification = creator.qualifiedDefinition?.qualification else {
            return "Qualified"
        }
        return qualification.verificationLevel == .safetyTested
            ? "Qualified (legacy safety evidence)"
            : "Qualified from Positive Examples"
    }
}

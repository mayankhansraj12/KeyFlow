import KeyFlowCore

extension GestureCalibrationQuality {
    var displayName: String {
        switch self {
        case .good: "Strong"
        case .acceptable: "Acceptable"
        case .defaultRecommended: "Defaults recommended"
        }
    }
}

extension GestureCalibrationResponsiveness {
    var title: String {
        switch self {
        case .productionDefaults: "Defaults recommended"
        case .moreResponsive: "More responsive"
        case .moreDeliberate: "More deliberate"
        case .mixed: "Mixed adjustments"
        }
    }

    var detail: String {
        switch self {
        case .productionDefaults:
            "KeyFlow's production thresholds already fit these trials, so a calibration profile would change nothing."
        case .moreResponsive:
            "Gestures commit sooner or tolerate more variation, and every safety control still stayed inactive in replay."
        case .moreDeliberate:
            "Gestures need slightly clearer movement. KeyFlow only proposes this when it removed a false or missed recognition in replay."
        case .mixed:
            "Some boundaries loosen and others tighten. Replay matched or improved on production defaults for every labelled trial."
        }
    }
}

extension GestureCalibrationRetryReason {
    var guidance: String {
        switch self {
        case let .wrongFingerCount(expected, actual):
            "Expected \(expected) fingers but detected \(actual). Lift every finger, then retry with exactly \(expected)."
        case .identityChanged: "A contact changed unexpectedly. Lift every finger and try again."
        case .timedOut: "The trial reached its time limit. Complete the motion and full lift sooner."
        case .captureOverflow: "The movement ran longer than one sample can hold. Lift soon after the motion."
        case let .insufficientFrames(minimum, actual):
            "Only \(actual) stable frames were recorded; at least \(minimum) are required. Move more steadily before lifting."
        case .releaseMissing: "Lift every finger together to complete the gesture."
        case .excessiveMovement: "Use a smaller, steadier movement for this trial."
        case .insufficientMovement: "Travel farther along the diagonal before lifting."
        case .wrongDirection: "Move in the direction shown above."
        case .wrongAxis: "Begin along the requested axis before adding any curve."
        case .clickMismatch: "Press once and release once while keeping the requested contacts down."
        case .falsePositive: "The movement was ambiguous. Make the instructed motion more deliberate."
        case .duplicateTerminalEvent, .missingRecognitionEvents:
            "KeyFlow could not identify one clean gesture. Lift and try again."
        case .invalidGeometry: "The trackpad reported an invalid sample. Lift and try again."
        case .candidateRegressed: "The candidate was less reliable than defaults. Repeat this control."
        case .attemptLimitReached: "One step reached three attempts without a usable sample."
        case let .insufficientAcceptedTrials(kind, minimum, actual):
            "The \(kind.rawValue) control has \(actual) accepted trial(s); \(minimum) required."
        }
    }

    var analysisGuidance: String {
        switch self {
        case .falsePositive:
            "At least one safety control still activated after tuning. The intentional and rejected motions did not leave a safe boundary."
        case .wrongAxis:
            "The tuned profile could not reliably separate horizontal and vertical movement."
        case .wrongDirection:
            "The tuned profile changed the direction of an intentional control."
        case .candidateRegressed:
            "The tuned profile was less reliable than KeyFlow's production defaults."
        default: guidance
        }
    }
}

extension GestureCalibrationRecognitionPhase {
    var displayName: String {
        switch self {
        case .waiting: "Waiting"
        case .undecided: "Tracking"
        case .vertical: "Vertical"
        case .horizontal: "Horizontal"
        case .tap: "Tap"
        case .physicalClick: "Click"
        case .released: "Released"
        case .cancelled: "Cancelled"
        }
    }
}

extension GestureCalibrationBlockReason {
    var description: String {
        switch self {
        case .providerUnavailable: "A compatible running trackpad provider is required."
        case .mappingsPaused: "Resume KeyFlow mappings before starting calibration."
        case .sessionAlreadyActive:
            "Another calibration or Gesture Studio inspection is using the trackpad. Close it, then start calibration again."
        }
    }
}

extension GestureCalibrationFailure {
    var description: String {
        switch self {
        case .preparationTimedOut:
            "Calibration waited too long for the next step, so KeyFlow restored normal gestures. Nothing was saved."
        case .providerStopped: "The trackpad provider stopped during calibration. Nothing was saved."
        case .configurationChanged:
            "Gesture settings changed during calibration, so the measurements no longer match them. Nothing was saved."
        case .lifecycleInterrupted:
            "The Mac slept, the screen locked, the window was minimized, or gestures were paused. Calibration never resumes from interrupted contacts, and nothing was saved."
        case .internalInvariant: "KeyFlow restored normal input after an internal calibration error."
        }
    }
}

extension GestureCalibrationOutcome {
    var title: String {
        switch self {
        case .appliedCalibration: "Calibration applied"
        case .restoredProductionDefaults: "Production defaults restored"
        case .keptCurrentSettings: "Settings unchanged"
        }
    }

    var detail: String {
        switch self {
        case .appliedCalibration:
            "Fixed tap, click, volume, and window-switcher recognition now use this trackpad profile."
        case .restoredProductionDefaults:
            "The saved calibration was removed. KeyFlow now uses its production gesture thresholds."
        case .keptCurrentSettings:
            "Nothing was saved. KeyFlow keeps the gesture settings that were active before calibration."
        }
    }

    var icon: String {
        switch self {
        case .appliedCalibration: "checkmark.seal.fill"
        case .restoredProductionDefaults: "arrow.uturn.backward.circle.fill"
        case .keptCurrentSettings: "checkmark.circle"
        }
    }
}

import Foundation
import KeyFlowCore

enum GestureCalibrationMode: String, CaseIterable, Identifiable {
    case quick
    case full

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quick: "Quick"
        case .full: "Full"
        }
    }

    var explanation: String {
        switch self {
        case .quick: "Calibrates only the gesture families currently enabled in KeyFlow."
        case .full: "Runs every control across one- to five-finger contact behavior."
        }
    }

}

enum GestureCalibrationTrialPlan {
    /// Two sweeps per direction give each axis the four samples its activation
    /// percentile needs; two diagonals are the minimum negative control.
    static let sweepRepetitions = 2
    static let stillnessDuration: TimeInterval = 3

    static func plan(
        for mode: GestureCalibrationMode,
        settings: GestureSettings
    ) throws -> [GestureCalibrationTrial] {
        let response = settings.volumePreferences.responseMilliseconds
        let trials =
            switch mode {
            case .quick: try quick(settings: settings)
            case .full: try standard()
            }
        return try trials.map { try $0.withVerticalResponse(milliseconds: response) }
    }

    static func quick(settings: GestureSettings) throws -> [GestureCalibrationTrial] {
        var trials: [GestureCalibrationTrial] = []
        var relevantFingerCounts: Set<Int> = []
        let discreteSettings = [settings.mute, settings.playPause, settings.screenshot, settings.customScreenshot]
            .filter(\.isEnabled)

        for setting in discreteSettings {
            relevantFingerCounts.insert(setting.trigger.fingerCount)
        }
        if settings.volumeAdjustment.isEnabled {
            relevantFingerCounts.insert(settings.volumeAdjustment.trigger.fingerCount)
        }
        if settings.interactiveWindowSwitcherEnabled { relevantFingerCounts.insert(4) }
        if relevantFingerCounts.isEmpty { relevantFingerCounts.insert(4) }

        for count in relevantFingerCounts.sorted() {
            trials.append(try neutral(fingerCount: count))
        }

        var includedDiscreteControls: Set<String> = []
        for setting in discreteSettings {
            let kind: GestureCalibrationTrialKind = setting.trigger.isPhysicalClick ? .physicalClick : .tap
            let fingerCount = setting.trigger.fingerCount
            let controlKey = "\(kind.rawValue)-\(fingerCount)"
            guard includedDiscreteControls.insert(controlKey).inserted else { continue }
            trials.append(try GestureCalibrationTrial(kind: kind, expectedFingerCount: fingerCount))
        }

        if settings.volumeAdjustment.isEnabled {
            trials += try sweeps(.verticalSweep, fingerCount: settings.volumeAdjustment.trigger.fingerCount)
        }
        if settings.interactiveWindowSwitcherEnabled {
            trials += try sweeps(.horizontalSweep, fingerCount: 4)
        }
        let controlFingerCount = relevantFingerCounts.contains(4) ? 4 : relevantFingerCounts.min() ?? 4
        if settings.volumeAdjustment.isEnabled || settings.interactiveWindowSwitcherEnabled {
            trials += try diagonals(fingerCount: controlFingerCount)
        }
        trials.append(try stillness(fingerCount: controlFingerCount))
        return trials
    }

    static func standard() throws -> [GestureCalibrationTrial] {
        var trials: [GestureCalibrationTrial] = []
        for fingerCount in GestureFrame.supportedContactCounts {
            trials.append(try neutral(fingerCount: fingerCount))
        }
        for fingerCount in 3...5 {
            trials.append(try GestureCalibrationTrial(kind: .tap, expectedFingerCount: fingerCount))
        }
        for fingerCount in 3...5 {
            trials.append(try GestureCalibrationTrial(kind: .physicalClick, expectedFingerCount: fingerCount))
        }
        for fingerCount in 4...5 {
            for direction in [GestureCalibrationDirection.up, .down] {
                trials.append(
                    try GestureCalibrationTrial(
                        kind: .verticalSweep,
                        expectedFingerCount: fingerCount,
                        direction: direction
                    )
                )
            }
        }
        trials += try sweeps(.horizontalSweep, fingerCount: 4)
        trials += try diagonals(fingerCount: 4)
        trials.append(try stillness(fingerCount: 4))
        return trials
    }

    private static func neutral(fingerCount: Int) throws -> GestureCalibrationTrial {
        try GestureCalibrationTrial(kind: .neutralContacts, expectedFingerCount: fingerCount, maximumDuration: 2)
    }

    /// Stillness needs a 650 ms hold plus a deliberate lift after confirmation.
    private static func stillness(fingerCount: Int) throws -> GestureCalibrationTrial {
        try GestureCalibrationTrial(
            kind: .stillnessRejection,
            expectedFingerCount: fingerCount,
            maximumDuration: stillnessDuration
        )
    }

    private static func sweeps(
        _ kind: GestureCalibrationTrialKind,
        fingerCount: Int
    ) throws -> [GestureCalibrationTrial] {
        let directions: [GestureCalibrationDirection] = kind == .verticalSweep ? [.up, .down] : [.left, .right]
        return try (0..<sweepRepetitions).flatMap { _ in
            try directions.map {
                try GestureCalibrationTrial(kind: kind, expectedFingerCount: fingerCount, direction: $0)
            }
        }
    }

    private static func diagonals(fingerCount: Int) throws -> [GestureCalibrationTrial] {
        try [GestureCalibrationDirection.diagonalUpRight, .diagonalDownLeft].map {
            try GestureCalibrationTrial(kind: .diagonalRejection, expectedFingerCount: fingerCount, direction: $0)
        }
    }
}

private extension GestureCalibrationTrial {
    func withVerticalResponse(milliseconds: Int) throws -> GestureCalibrationTrial {
        try GestureCalibrationTrial(
            id: id,
            kind: kind,
            expectedFingerCount: expectedFingerCount,
            direction: direction,
            attempt: attempt,
            maximumDuration: maximumDuration,
            verticalResponseMilliseconds: milliseconds
        )
    }
}

private extension DiscreteGestureTrigger {
    var fingerCount: Int {
        switch self {
        case .threeFingerTap, .threeFingerClick: 3
        case .fourFingerTap, .fourFingerClick: 4
        case .fiveFingerTap, .fiveFingerClick: 5
        }
    }

    var isPhysicalClick: Bool {
        switch self {
        case .threeFingerClick, .fourFingerClick, .fiveFingerClick: true
        case .threeFingerTap, .fourFingerTap, .fiveFingerTap: false
        }
    }
}

private extension VerticalGestureTrigger {
    var fingerCount: Int {
        switch self {
        case .threeFinger: 3
        case .fourFinger: 4
        case .fiveFinger: 5
        }
    }
}

extension GestureCalibrationTrial {
    var instructionTitle: String {
        let fingers = Self.fingerLabel(expectedFingerCount)
        return switch (kind, direction) {
        case (.neutralContacts, _): "Rest \(fingers) on the trackpad"
        case (.tap, _): "Tap with \(fingers)"
        case (.physicalClick, _): "Click with \(fingers)"
        case (.verticalSweep, .up): "Sweep up with \(fingers)"
        case (.verticalSweep, .down): "Sweep down with \(fingers)"
        case (.horizontalSweep, .left): "Sweep left with \(fingers)"
        case (.horizontalSweep, .right): "Sweep right with \(fingers)"
        case (.diagonalRejection, .diagonalUpRight): "Move \(fingers) diagonally up and right"
        case (.diagonalRejection, .diagonalDownLeft): "Move \(fingers) diagonally down and left"
        case (.stillnessRejection, _): "Hold \(fingers) still"
        case (.verticalSweep, _): "Sweep vertically with \(fingers)"
        case (.horizontalSweep, _): "Sweep horizontally with \(fingers)"
        case (.diagonalRejection, _): "Move diagonally with \(fingers)"
        }
    }

    var instructionDetail: String {
        switch kind {
        case .neutralContacts: "Hold naturally until KeyFlow confirms a stable sample."
        case .tap: "Touch and release once without pressing the trackpad."
        case .physicalClick: "Press once, then release all fingers. This will not run an action."
        case .verticalSweep: "Keep every finger down, move in the shown direction, then release."
        case .horizontalSweep: "Move steadily in the shown direction and lift to finish."
        case .diagonalRejection:
            "Travel clearly along the diagonal, about a finger's width or more, then lift. KeyFlow should not commit to an axis."
        case .stillnessRejection: "Remain still until the stability check completes."
        }
    }

    static func fingerLabel(_ count: Int) -> String {
        switch count {
        case 1: "one finger"
        case 2: "two fingers"
        case 3: "three fingers"
        case 4: "four fingers"
        case 5: "five fingers"
        default: "\(count) fingers"
        }
    }
}

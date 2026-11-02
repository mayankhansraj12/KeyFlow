import Foundation
import KeyFlowCore

extension AppModel {
    /// Gestures owned by macOS (warnings) and by enabled fixed KeyFlow
    /// features (blocking) that a custom gesture must be checked against.
    var gestureStudioReservations: [GestureReservation] {
        Self.macOSGestureReservations + fixedKeyFlowReservations
    }

    /// macOS trackpad gestures for each contact count, as configured by
    /// default or commonly enabled in System Settings › Trackpad.
    static let macOSGestureReservations: [GestureReservation] = [
        GestureReservation(owner: .macOS("pointer movement"), fingerCount: 1, family: .anyTranslation),
        GestureReservation(owner: .macOS("primary click"), fingerCount: 1, family: .tap),
        GestureReservation(owner: .macOS("primary click"), fingerCount: 1, family: .physicalClick),
        GestureReservation(
            owner: .macOS("two-finger scrolling and navigation"),
            fingerCount: 2,
            family: .anyTranslation
        ),
        GestureReservation(owner: .macOS("secondary click"), fingerCount: 2, family: .tap),
        GestureReservation(owner: .macOS("secondary click"), fingerCount: 2, family: .physicalClick),
        GestureReservation(owner: .macOS("pinch or spread"), fingerCount: 2, family: .scale),
        GestureReservation(owner: .macOS("rotation"), fingerCount: 2, family: .rotation),
        GestureReservation(owner: .macOS("system trackpad gestures"), fingerCount: 3, family: .anyTranslation),
        GestureReservation(owner: .macOS("look up and data detectors"), fingerCount: 3, family: .tap),
        GestureReservation(
            owner: .macOS("swiping between spaces, Mission Control, and App Exposé"),
            fingerCount: 4,
            family: .anyTranslation
        ),
        GestureReservation(owner: .macOS("Launchpad and Show Desktop"), fingerCount: 4, family: .scale),
        GestureReservation(owner: .macOS("Launchpad and Show Desktop"), fingerCount: 5, family: .scale),
    ]

    private var fixedKeyFlowReservations: [GestureReservation] {
        var reservations: [GestureReservation] = []
        if gestureSettings.volumeAdjustment.isEnabled {
            reservations.append(
                GestureReservation(
                    owner: .keyFlowFixed("Volume Adjustment"),
                    fingerCount: gestureSettings.volumeAdjustment.trigger == .fiveFinger ? 5 : 4,
                    family: .verticalTranslation
                )
            )
        }
        if gestureSettings.interactiveWindowSwitcherEnabled {
            reservations.append(
                GestureReservation(
                    owner: .keyFlowFixed("Window Switcher"),
                    fingerCount: 4,
                    family: .horizontalTranslation
                )
            )
        }
        let discreteFeatures: [(String, GestureFeatureSetting<DiscreteGestureTrigger>)] = [
            ("Mute / Unmute", gestureSettings.mute),
            ("Play / Pause", gestureSettings.playPause),
            ("Screenshot", gestureSettings.screenshot),
            ("Custom Screenshot", gestureSettings.customScreenshot),
        ]
        for (name, feature) in discreteFeatures where feature.isEnabled {
            let trigger = feature.trigger.triggerKind
            reservations.append(
                GestureReservation(
                    owner: .keyFlowFixed(name),
                    fingerCount: trigger.fingerCount ?? 4,
                    family: trigger.isPhysicalClick ? .physicalClick : .tap
                )
            )
        }
        return reservations
    }
}

private extension TriggerKind {
    var isPhysicalClick: Bool {
        switch self {
        case .threeFingerClick, .fourFingerClick, .fiveFingerClick: true
        default: false
        }
    }
}
